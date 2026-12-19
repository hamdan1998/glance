# Security Policy

## Scope
Glance operates **100% locally** between your Mac and your Android device over USB-C or your local Wi-Fi network. It makes no external network calls, includes no analytics/telemetry SDKs, and relies solely on standard Android ADB authorization (RSA key verification on your Android device).

## Reporting a Vulnerability
If you discover a security vulnerability in Glance (for example, shell argument injection in ADB commands, unsafe file path handling during pull/push transfers, or clipboard handling issues), please report it privately using GitHub Security Advisories (**Security → Advisories → Report a vulnerability**) rather than opening a public issue.

We will acknowledge reports promptly and coordinate a fix before public disclosure.
