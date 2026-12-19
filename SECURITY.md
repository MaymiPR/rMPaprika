# Security

The rmPaprika app holds, on the reMarkable, the address of its server and a token for it. The server, the Paprika
integration of [rmfakecloud-rs](https://github.com/MaymiPR/rmfakecloud-rs), holds the login of the Paprika account. A
way to read the token, or to make the app run something from the content of a list, is a security bug of this
project; a way to read the login or to reach the API without the token is one of rmfakecloud-rs, reported there.

Please report one privately with GitHub's **Report a vulnerability** button (Security tab > Advisories), not in a
public issue. Include the app's version, the reMarkable's software version, and the steps that trigger it. Leave
out your own host names, addresses, logins and tokens.

Fixes go into the next release; only the latest release is supported.

After a report: an answer within 7 days, and a fix or a plan within 30. A fix is released before its details are
made public; the advisory then names the fixed version and credits the reporter, if they want that. How a fix is
made is in [CONTRIBUTING.md](https://github.com/MaymiPR/rmfakecloud-rs/blob/main/CONTRIBUTING.md#security-fixes).

Every release lists its files in `SHA256SUMS.txt` and carries GitHub build provenance attestations
(`gh attestation verify <file> --repo MaymiPR/rmPaprika`). No other download location is the project's. The image
`ghcr.io/maymipr/rmpaprika` held the project's own server up to 1.0.0-rc.1 and gets no further versions.

`config.qml` holds a secret: it is readable by the reMarkable's own user only and is never attached to an issue.
