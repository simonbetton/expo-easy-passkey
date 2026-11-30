---
"expo-easy-passkey": patch
---

Omit `authenticatorAttachment` from Android registration and authentication responses when the credential provider leaves it absent or returns null. Responses still include the attachment when the provider reports `platform` or `cross-platform`.
