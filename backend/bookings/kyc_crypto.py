"""
Symmetric at-rest encryption helpers for sensitive KYC fields and document blobs.
Uses Fernet with an explicit KYC_ENCRYPTION_KEY or a key derived from Django SECRET_KEY.
Legacy unencrypted values are returned untouched so existing DB rows stay compatible.
"""

import base64
import hashlib
import os
from django.conf import settings

try:
    from cryptography.fernet import Fernet, InvalidToken
except ImportError:  # pragma: no cover
    Fernet = None
    InvalidToken = Exception

ENC_PREFIX = 'enc::'


def _get_fernet():
    if Fernet is None:
        return None
    raw_key = (os.getenv('KYC_ENCRYPTION_KEY') or '').strip()
    if raw_key:
        try:
            return Fernet(raw_key.encode('utf-8'))
        except Exception:
            digest = hashlib.sha256(raw_key.encode('utf-8')).digest()
            return Fernet(base64.urlsafe_b64encode(digest))
    digest = hashlib.sha256(str(settings.SECRET_KEY).encode('utf-8')).digest()
    return Fernet(base64.urlsafe_b64encode(digest))


def encrypt_kyc_secret(value):
    text = str(value or '').strip()
    if not text:
        return value
    if text.startswith(ENC_PREFIX):
        return text
    f = _get_fernet()
    if not f:
        return text
    token = f.encrypt(text.encode('utf-8')).decode('utf-8')
    return f"{ENC_PREFIX}{token}"


def decrypt_kyc_secret(value):
    text = str(value or '').strip()
    if not text or not text.startswith(ENC_PREFIX):
        return text
    f = _get_fernet()
    if not f:
        return text
    raw_token = text[len(ENC_PREFIX):].encode('utf-8')
    try:
        return f.decrypt(raw_token).decode('utf-8')
    except InvalidToken:
        return ''
