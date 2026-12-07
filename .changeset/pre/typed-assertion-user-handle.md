---
"expo-easy-passkey": patch
---

Omit `response.userHandle` from authentication responses when the native platform returns null or leaves it absent. Present handles remain base64url strings, matching the WebAuthn JSON accepted by SimpleWebAuthn.
