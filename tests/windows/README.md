# Windows integration tests

The Windows jobs exercise the real non-interactive bootstrap and update paths under both the normal execution policy and `AllSigned`.

- `assert-migration.ps1` verifies recovery from broken managed links without modifying unrelated broken links.
- `assert-fonts.ps1` verifies that every downloaded baseline font exists in the current-user Fonts directory and has a matching HKCU font registration.
- `assert-state.ps1` validates the normal-policy runtime state.
- `assert-allsigned.ps1` validates signatures, trusted certificate state, modules, and profile startup under `AllSigned`.

Scripts executed after `AllSigned` becomes effective must run through the repository CMD signing bridge.

## Shared CI matrix

The workflow uses one Windows matrix with the existing `windows` and
`windows-allsigned` check names. Both entries prepare fixtures, bootstrap,
assert the installed state, run the update fixture, and reassert the state.

`run-assertions.cmd bootstrap|update` dispatches the same checks according to
`DOTFILES_CI_POLICY` (`normal` or `allsigned`). Only the `allsigned` mode
uses `scripts/windows/invoke-ps-script.cmd` to sign and run PowerShell tests.
The AllSigned policy setup and smoke test remain exclusive to that matrix
entry. Installer mock regressions run only in the normal Windows entry.

`validate-installers.ps1` also uses mocked manifests, prompts, and WinGet
calls to exercise interactive optional selections (ranges, deduplication,
invalid choices, update forwarding) and ensure non-interactive operation
never prompts. This unit-level coverage does not launch Windows optional
applications or WSL.
