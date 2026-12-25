# Agent notes for gla

Working facts for anyone (human or `@claude`) developing this repo itself.

## Layout

- `templates/`: the GitLab CI templates that a consumer includes.
- `scripts/`: what the templates fetch at run time.
  `scripts/lib/` holds the shell modules of `claude-review.sh` and `claude-respond.sh`,
  and `scripts/R/` holds the helpers of `lint-codequality.R`.
- `tests/`: `lib/` for bats, `R/` for testthat, and `test_*.py` for the Python checker.
- `docs/`: the `@claude` setup guide and one design record.
- `.gitlab-ci.yml` runs gla's own templates on GitLab.
  `.github/workflows/` tests and reviews pull requests on GitHub, where changes are merged.

A new file in `scripts/lib/` or `scripts/R/` must also be added to the list in the template that fetches it.
`tests/lib/lint_r_helpers_fetch.bats` fails when the R list is out of date.
For `scripts/lib/`, `check-lib-files-sync` in `.gitlab-ci.yml` compares only the respond job's `LIB_FILES`,
and it runs on GitLab, not on a GitHub pull request.
The review job names its own files in `templates/claude.yml`, and nothing checks that list against what the script sources.

## Tests

Run these from the repository root:

```bash
bats tests/lib/                                         # needs jq, git, ruby, curl and python3
python3 -m unittest discover -s tests -p "test_*.py"
Rscript -e 'testthat::test_file("tests/R/test-codequality.R", stop_on_failure = TRUE)'  # needs testthat, digest and jsonlite
```

`.github/workflows/tests.yml` and `.gitlab-ci.yml` run the same three commands, so change them together.

## Releases

- Add each change that a consumer can see to `CHANGELOG.md`, under Unreleased.
- No tag exists on GitHub yet.
  Ezra chooses the version scheme in [#16](https://github.com/Morrison-Lab/gla/issues/16), so don't create a tag before that.
- A consumer on `ref: main` gets a merge at once, so a breaking change needs its migration steps in the same pull request.
- `templates/check-new-line-breaks.yml` pins its script by commit and checksum.
  To change `scripts/check-new-line-breaks.py`, commit the script,
  then set `GLA_NLB_REF`, the same SHA in the `TARGET_REF` fallback, and `GLA_NLB_SHA256` in a second commit.
  Merge that pull request with a merge commit, because a squash drops the commit that the pin names.

## Known gotchas

- **Reviewer-assignment API**: `glab api -X PUT "projects/<project-id>/merge_requests/<mr-iid>" -f "reviewer_ids=<reviewer-id>"`.
  Use `reviewer_ids=<reviewer-id>` with no brackets; `reviewer_ids[]=<reviewer-id>` returns
  HTTP 400.
- **`.gitlab/scripts/` pollution**: `git add -A` in `commit-push.sh`,
  `git-push-issue.sh`, and `apply-changes.sh` used to stage this repo's own
  vendored runtime scripts (fetched into `.gitlab/scripts/` by `before_script`)
  alongside LLM edits.
  Fixed by scoping to `git add -A -- . ':!.gitlab/scripts'` at all three
  call sites.
- **`claude-review` CI timing**: the review job runs on push, before the MR
  exists.
  When the MR is opened after the push, the job finds no open MR and skips.
  Mitigation: post a self-review manually as an MR comment.
- **GitHub Actions review**: pull requests on GitHub are reviewed by
  `.github/workflows/claude-review.yml`, a caller of `Morrison-Lab/gha`;
  a trusted author's `/review` comment re-runs it.
  This is separate from the GitLab `claude-review` job above.
- **Placeholders stay**: this repository is public, so it never names
  the real GitLab host, a personal namespace, or a private repository.
  `gitlab.example.com` and `example-group/...` stay in the templates and
  docs, and a consumer sets its real values in its own CI variables
  (Ezra, 2026-11-11, when closing #21).

<!-- ai-config:begin (managed by Morrison-Lab/ai-config scripts/wire-repo-config.py) -->
## Cross-project agent rules (ai-config)

This repository follows the maintainer's cross-project agent rules in
[Morrison-Lab/ai-config](https://github.com/Morrison-Lab/ai-config).
If your harness has not already loaded them (Claude Code loads them through
the ai-config plugin), read
[AGENTS.md](https://github.com/Morrison-Lab/ai-config/blob/main/AGENTS.md)
before starting work, and follow it alongside this file.
This file's own instructions add to those rules, and win only where they are
more specific.
<!-- ai-config:end -->
