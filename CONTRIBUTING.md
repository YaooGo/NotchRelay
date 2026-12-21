# Contributing to NotchRelay

Thank you for contributing to **NotchRelay**! This project follows standard **GitHub Flow** so changes stay small, reviewable, and continuously verified by CI.

---

## 1. Standard Workflow (Issue → Branch → PR → Squash Merge)

1. **Open or pick an Issue**
   - Every feature, bug fix, or chore starts from a GitHub Issue with clear acceptance criteria and appropriate labels (`core/go`, `macos/swift`, `ci`, `docs`, `governance`).
2. **Create a feature branch from latest `main`**
   - Direct pushes to `main` are blocked by branch protection rules.
   - Branch naming format: `<type>/<issue-number>-<short-slug>`
     - `feat/2-window-switcher`
     - `fix/7-codex-empty-rollout`
     - `chore/1-repo-governance`
     - `docs/5-demo-gif`
   ```bash
   git checkout main
   git pull --rebase origin main
   git checkout -b feat/2-window-switcher
   ```
3. **Make focused commits (Conventional Commits)**
   - Format: `<type>(<scope>): <imperative summary>`
   - Examples:
     - `feat(macos): add 5h and 24h rolling window toggle`
     - `fix(agy): trim quoted paths in compact transcript args`
     - `test(claude): cover content-block user messages`
     - `chore(ci): add release workflow for macos dmg`
4. **Verify locally before pushing**
   ```bash
   make test-core     # Runs go vet ./... and go test -race -count=1 ./...
   make build-macos   # Runs swift build -c release (required on macOS when editing macos/)
   ```
5. **Open a Pull Request**
   - Push your branch and open a PR targeting `main`:
     ```bash
     git push -u origin HEAD
     gh pr create --fill
     ```
   - Include `Closes #<issue-number>` in the PR description so merging automatically closes the linked issue.
   - Ensure all required CI checks pass:
     - `Go Core (vet & test -race) (ubuntu-latest)`
     - `Go Core (vet & test -race) (macos-latest)`
     - `macOS SwiftUI App (build)`
6. **Review & Squash Merge**
   - Review the diff in the PR (`Files changed`), resolve all review comments, and merge using **Squash and merge**.
   - GitHub automatically deletes the remote branch on merge. Sync locally afterward:
     ```bash
     git checkout main
     git pull --rebase origin main
     git branch -d <your-branch>
     ```

---

## 2. Offline Deterministic Testing

Adapters read local session directories that can be overridden via environment variables for reproducible offline tests:

- `NOTCHRELAY_AGY_DIR`
- `NOTCHRELAY_CODEX_DIR`
- `NOTCHRELAY_CLAUDE_DIR`
- `NOTCHRELAY_CONFIG`

Never commit real personal transcripts, tokens, or credentials into test fixtures.

---

## 3. Releases

Update `core/cmd/notchrelay/VERSION` and the bundle build number before merging.
After CI passes, use a clean checkout of the merged commit on Apple Silicon with
the macOS 27.3 SDK and prepare release notes outside the checkout.
The tag workflow verifies the staged installer and publishes the draft with
four CLI archives and SHA-256 checksums. It stops if the native extension is missing.

```bash
set -e
tag="v$(cat core/cmd/notchrelay/VERSION)"
make verify
export NOTCHRELAY_SIGN_IDENTITY=-
NOTCHRELAY_COMPAT=1 make dmg
make dmg-intel
make dmg
for dmg in "dist/NotchRelay-$tag-macos-arm64.dmg" "dist/NotchRelay-$tag-macos-x86_64.dmg" "dist/NotchRelay-$tag-macos-arm64-island.dmg"; do
  ./scripts/verify-dmg.sh "$dmg"
done
gh release create "$tag" \
  "dist/NotchRelay-$tag-macos-arm64.dmg" \
  "dist/NotchRelay-$tag-macos-x86_64.dmg" \
  "dist/NotchRelay-$tag-macos-arm64-island.dmg" \
  --draft --target "$(git rev-parse HEAD)" --title "NotchRelay $tag" --notes-file /tmp/release-notes.md
git tag -a "$tag" -m "Release $tag"
git push origin "$tag"
```
