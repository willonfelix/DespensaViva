const express = require('express');
const bcrypt = require('bcryptjs');
const crypto = require('crypto');
const db = require('../config/data');
const { signToken } = require('../config/auth');
const requireAuth = require('../middlewares/auth');
const emailSender = require('../lib/email/emailSender');

const router = express.Router();
const OTP_EXPIRATION_MINUTES = 5;
const MAX_OTP_ATTEMPTS = 5;
const OTP_BLOCK_MINUTES = 1;

function normalizeEmail(email) {
  return String(email || '').trim().toLowerCase();
}

function isValidEmail(email) {
  return /^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(email);
}

router.post('/register', async (req, res, next) => {
  try {
    const { email, password, name } = req.body || {};
    const normalized = normalizeEmail(email);

    if (!normalized || !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(normalized)) {
      return res.status(400).json({ error: 'Informe um e-mail válido.' });
    }
    if (!password || String(password).length < 6) {
      return res.status(400).json({ error: 'A senha deve ter no mínimo 6 caracteres.' });
    }

    const existing = await db.query('SELECT id FROM users WHERE email = $1', [normalized]);
    if (existing.rows.length > 0) {
      return res.status(409).json({ error: 'Este e-mail já está cadastrado.' });
    }

    const passwordHash = await bcrypt.hash(String(password), 10);
    const result = await db.query(
      `INSERT INTO users (email, name, password_hash)
       VALUES ($1, $2, $3)
       RETURNING id, email, name, created_at`,
      [normalized, name ? String(name).trim() : null, passwordHash]
    );

    const user = result.rows[0];
    const token = signToken(user);
    return res.status(201).json({ token, user });
  } catch (err) {
    return next(err);
  }
});

router.post('/login', async (req, res, next) => {
  try {
    const { email, password } = req.body || {};
    const normalized = normalizeEmail(email);

    if (!normalized || !password) {
      return res.status(400).json({ error: 'Informe e-mail e senha.' });
    }

    const result = await db.query(
      'SELECT id, email, name, password_hash, created_at FROM users WHERE email = $1',
      [normalized]
    );
    if (result.rows.length === 0) {
      return res.status(401).json({ error: 'E-mail ou senha incorretos.' });
    }

    const user = result.rows[0];
    const valid = await bcrypt.compare(String(password), user.password_hash);
    if (!valid) {
      return res.status(401).json({ error: 'E-mail ou senha incorretos.' });
    }

    delete user.password_hash;
    const token = signToken(user);
    await db.query(
      `INSERT INTO audit_logs (user_id, environment_id, action, entity, entity_id, details)
       VALUES ($1, NULL, 'auth.login', 'user', $2, $3)`,
      [user.id, String(user.id), JSON.stringify({ email: user.email })]
    );
    return res.json({ token, user });
  } catch (err) {
    return next(err);
  }
});

router.post('/forgot-password', async (req, res, next) => {
  try {
    const email = normalizeEmail(req.body?.email);
    if (!isValidEmail(email)) {
      return res.status(400).json({ error: 'Informe um e-mail válido.' });
    }

    const userResult = await db.query(
      'SELECT email, name FROM users WHERE email = $1',
      [email]
    );
    if (userResult.rows.length > 0) {
      await db.query(
        'UPDATE otp_codes SET usado_em = CURRENT_TIMESTAMP WHERE email = $1 AND usado_em IS NULL',
        [email]
      );

      const codigo = crypto.randomInt(100000, 1000000).toString();
      await db.query(
        `INSERT INTO otp_codes (email, codigo, expira_em)
         VALUES ($1, $2, CURRENT_TIMESTAMP + ($3 * INTERVAL '1 minute'))`,
        [email, codigo, OTP_EXPIRATION_MINUTES]
      );

      const sent = await emailSender.sendOtp(email, codigo, userResult.rows[0].name);
      if (!sent) {
        console.error('[AUTH] Não foi possível enviar o código de redefinição.');
        if (process.env.NODE_ENV === 'production') {
          await db.query(
            'UPDATE otp_codes SET usado_em = CURRENT_TIMESTAMP WHERE email = $1 AND codigo = $2 AND usado_em IS NULL',
            [email, codigo]
          );
        }
      }
    }

    return res.json({
      message: 'Se o e-mail estiver cadastrado, enviaremos um código.',
    });
  } catch (err) {
    return next(err);
  }
});

router.post('/reset-password', async (req, res, next) => {
  const email = normalizeEmail(req.body?.email);
  const otp = String(req.body?.otp || '').trim();
  const newPassword = String(req.body?.new_password || '');

  if (!isValidEmail(email)) {
    return res.status(400).json({ error: 'Informe um e-mail válido.' });
  }
  if (!/^\d{6}$/.test(otp)) {
    return res.status(400).json({ error: 'Informe o código de 6 dígitos.' });
  }
  if (newPassword.length < 6) {
    return res.status(400).json({ error: 'A senha deve ter no mínimo 6 caracteres.' });
  }

  let client;
  let transactionStarted = false;
  try {
    client = await db.getPool().connect();
    await client.query('BEGIN');
    transactionStarted = true;

    const otpResult = await client.query(
      `SELECT id, codigo, tentativas, bloqueado_ate
       FROM otp_codes
       WHERE email = $1 AND usado_em IS NULL AND expira_em > CURRENT_TIMESTAMP
       ORDER BY created_at DESC
       LIMIT 1
       FOR UPDATE`,
      [email]
    );

    if (otpResult.rows.length === 0) {
      await client.query('ROLLBACK');
      transactionStarted = false;
      return res.status(400).json({ error: 'Código inválido ou expirado.' });
    }

    const record = otpResult.rows[0];
    if (record.bloqueado_ate && record.bloqueado_ate > new Date()) {
      await client.query('ROLLBACK');
      transactionStarted = false;
      return res.status(429).json({ error: 'Muitas tentativas. Aguarde 1 minuto.' });
    }

    if (record.codigo !== otp) {
      const attempts = record.tentativas + 1;
      const blocked = attempts >= MAX_OTP_ATTEMPTS;
      await client.query(
        `UPDATE otp_codes
         SET tentativas = $2,
             bloqueado_ate = CASE
               WHEN $3 THEN CURRENT_TIMESTAMP + ($4 * INTERVAL '1 minute')
               ELSE bloqueado_ate
             END
         WHERE id = $1`,
        [record.id, attempts, blocked, OTP_BLOCK_MINUTES]
      );
      await client.query('COMMIT');
      transactionStarted = false;

      return res.status(400).json({
        error: blocked
          ? 'Código inválido. Muitas tentativas. Aguarde 1 minuto.'
          : `Código inválido. Restam ${MAX_OTP_ATTEMPTS - attempts} tentativa(s).`,
      });
    }

    const passwordHash = await bcrypt.hash(newPassword, 10);
    const userUpdate = await client.query(
      'UPDATE users SET password_hash = $1 WHERE email = $2 RETURNING id',
      [passwordHash, email]
    );
    if (userUpdate.rows.length === 0) {
      await client.query('ROLLBACK');
      transactionStarted = false;
      return res.status(400).json({ error: 'Código inválido ou expirado.' });
    }
    await client.query(
      'UPDATE otp_codes SET usado_em = CURRENT_TIMESTAMP WHERE id = $1',
      [record.id]
    );
    await client.query('COMMIT');
    transactionStarted = false;

    return res.json({ message: 'Senha redefinida com sucesso.' });
  } catch (err) {
    if (client && transactionStarted) {
      try {
        await client.query('ROLLBACK');
      } catch (rollbackError) {
        console.error('[AUTH] Falha ao reverter redefinição de senha:', rollbackError.message);
      }
    }
    return next(err);
  } finally {
    if (client) client.release();
  }
});

router.get('/me', requireAuth, async (req, res, next) => {
  try {
    const result = await db.query(
      `SELECT id, email, name, created_at,
              gemini_api_key IS NOT NULL AND gemini_api_key <> '' AS has_gemini_key
       FROM users WHERE id = $1`,
      [req.userId]
    );
    if (result.rows.length === 0) {
      return res.status(404).json({ error: 'Usuário não encontrado.' });
    }
    return res.json({ user: result.rows[0] });
  } catch (err) {
    return next(err);
  }
});

module.exports = router;