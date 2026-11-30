# Security

Please use GitHub’s private vulnerability reporting on the repository’s Security tab. Do not post workspace data, invite codes, session credentials, or a private host address in a public issue.

Blocker’s GitHub releases contain the app and its signed update feed. Workspace data is stored on the host Mac. The LAN listener is off until an owner enables it, and Blocker verifies the host’s certificate against the fingerprint in the invite before sending credentials. Public downloads grant no workspace access. See the [security and connection design](docs/architecture.md).
