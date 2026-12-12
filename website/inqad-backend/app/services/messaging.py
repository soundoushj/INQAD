"""SMS and email delivery. `console` providers only log and are refused in production (see config)."""
import logging
import smtplib
from email.message import EmailMessage

import httpx

from ..config import get_settings

log = logging.getLogger("inqad.messaging")


class DeliveryError(Exception):
    pass


def send_sms(to: str, text: str) -> None:
    s = get_settings()
    if s.sms_provider == "console":
        log.warning("DEV SMS to %s: %s", to, text)
        return
    if s.sms_provider == "twilio":
        try:
            r = httpx.post(
                f"https://api.twilio.com/2010-04-01/Accounts/{s.twilio_account_sid}/Messages.json",
                data={"To": to, "From": s.twilio_from, "Body": text},
                auth=(s.twilio_account_sid, s.twilio_auth_token), timeout=10)
        except httpx.HTTPError as exc:
            raise DeliveryError("sms provider unreachable") from exc
        if r.status_code >= 300:
            raise DeliveryError(f"sms provider error {r.status_code}")
        return
    raise DeliveryError(f"unknown SMS provider {s.sms_provider}")


def send_email(to: str, subject: str, body: str) -> None:
    s = get_settings()
    if s.email_provider == "console":
        log.warning("DEV EMAIL to %s | %s\n%s", to, subject, body)
        return
    if s.email_provider == "smtp":
        msg = EmailMessage()
        msg["From"], msg["To"], msg["Subject"] = s.email_from, to, subject
        msg.set_content(body)
        try:
            with smtplib.SMTP(s.smtp_host, s.smtp_port, timeout=10) as smtp:
                smtp.starttls()
                if s.smtp_user:
                    smtp.login(s.smtp_user, s.smtp_password)
                smtp.send_message(msg)
        except (smtplib.SMTPException, OSError) as exc:
            raise DeliveryError("smtp error") from exc
        return
    raise DeliveryError(f"unknown email provider {s.email_provider}")
