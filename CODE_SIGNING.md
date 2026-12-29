# Code Signing Policy

Windows releases of the VALKS FOREVER Launcher are code-signed through the
[SignPath Foundation](https://signpath.org/) free open-source program.
The publisher name shown by Windows is "SignPath Foundation".

- Source code: this repository (MIT, see `LICENSE`).
- Builds run on GitHub-hosted Windows runners from a tagged release;
  no locally built binaries are signed.
- Each signing request is manually approved by the project maintainer
  (author, reviewer and approver: the VALKS FOREVER maintainer) before
  SignPath signs the artifact.
- Only `L2 Valks.exe`, built solely from `src/main.go` in this repository,
  is signed. Game/client files are downloaded at run time from the VALKS
  server and are not part of the signed artifact or this repository.
