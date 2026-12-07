const nodemailer = require('nodemailer');

function escapeHtml(value) {
  return String(value || '').replace(/[&<>"']/g, (character) => ({
    '&': '&amp;',
    '<': '&lt;',
    '>': '&gt;',
    '"': '&quot;',
    "'": '&#39;',
  })[character]);
}

function createTransport() {
  const host = process.env.SMTP_HOST;
  const port = Number(process.env.SMTP_PORT) || 465;
  const user = process.env.SMTP_USER;
  const pass = process.env.SMTP_PASS;

  if (!host || !user || !pass) return null;

  return nodemailer.createTransport({
    host,
    port,
    secure: port === 465,
    auth: { user, pass },
    connectionTimeout: 10000,
    greetingTimeout: 10000,
    socketTimeout: 10000,
  });
}

function buildHtml(codigo, nome) {
  const safeName = escapeHtml(nome || 'usuário');
  return `<!DOCTYPE html>
<html lang="pt-BR">
<head><meta charset="utf-8"></head>
<body style="font-family:Arial,sans-serif;background:#f4f7f4;padding:24px;color:#243024">
  <div style="max-width:480px;margin:24px auto;background:#fff;border-radius:12px;padding:32px;text-align:center">
    <h1 style="color:#2e7d32">DespensaViva</h1>
    <p>Olá, <strong>${safeName}</strong>.</p>
    <p>Use este código para redefinir sua senha:</p>
    <p style="font-size:32px;font-weight:bold;letter-spacing:8px;color:#2e7d32">${codigo}</p>
    <p>O código expira em 5 minutos. Se você não solicitou a redefinição, ignore este e-mail.</p>
  </div>
</body>
</html>`;
}

async function sendOtp(email, codigo, nome) {
  const transporter = createTransport();
  const from = process.env.SMTP_FROM || process.env.SMTP_USER;

  if (!transporter || !from) {
    if (process.env.NODE_ENV === 'production') {
      console.error('[EMAIL] Configuração SMTP incompleta.');
    } else {
      console.warn('[EMAIL] SMTP não configurado; usando modo de desenvolvimento.');
      console.log(`[DEV] OTP para ${email}: ${codigo}`);
    }
    return false;
  }

  try {
    await transporter.sendMail({
      from: `"DespensaViva" <${from}>`,
      to: email,
      subject: 'Código para redefinir sua senha - DespensaViva',
      text: `Olá, ${nome || 'usuário'}. Seu código para redefinir sua senha é ${codigo}. Ele expira em 5 minutos.`,
      html: buildHtml(codigo, nome),
    });
    return true;
  } catch (error) {
    console.error('[EMAIL] Falha ao enviar o código de redefinição:', error.message);
    return false;
  }
}

module.exports = { sendOtp };
