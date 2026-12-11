# Security

rMPaprika Server holds the login of a Paprika account and, when handwriting is used, the keys of a MyScript
account, and answers the reMarkable on its API with a token. A way to read one of them, to reach the API without the
token, or to make the server or the app run something from the content of a list, is a security bug.

Please report one privately with GitHub's **Report a vulnerability** button (Security tab > Advisories), not in a
public issue. Include the part and its version, the reMarkable's software version, and the steps that trigger it. Leave
out your own host names, addresses, logins and tokens.

Fixes go into the next release; only the latest release is supported.

Every release lists its files in `SHA256SUMS.txt` and carries GitHub build provenance attestations
(`gh attestation verify <file> --repo MaymiPR/rMPaprika`). The image is `ghcr.io/maymipr/rmpaprika`; no other image
and no other download location is the project's.

The values in `.env` are secrets: the file is readable by its owner only and is never attached to an issue.
