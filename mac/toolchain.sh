#!/bin/sh
# mac/toolchain.sh [--force]
#
# Starts the Toolchain workflow on GitHub Actions and follows it: the same as Actions -> Toolchain -> Run workflow.
# It builds xSDK's compiler and libxsdk.a at the commit .xsdk-version pins and publishes them as a release, which
# every build then fetches. Needed once in the template repository, and again only after .xsdk-version changes;
# copies of the template use the template's release. It takes about an hour, on GitHub's runners, not on this Mac.
#
# --force builds and replaces the release even if it exists.
set -eu
. "$(dirname "$0")/lib.sh"

force=false
for arg in "$@"; do
	case "$arg" in
	--force) force=true ;;
	-h | --help)
		sed -n '2,9s/^# \{0,1\}//p' "$0"
		exit 0
		;;
	*) die "unknown argument $arg" ;;
	esac
done

repo_init
make_tmp
have_github_token ||
	die "starting a workflow needs your GitHub token, which git stores in the Keychain at the first push (README.md, \"GitHub token\")"
branch=$(git -C "$ROOT" symbolic-ref --short -q HEAD) || die "you are on no branch (a detached HEAD): check one out first"
case "$branch" in
*[\"\\]*) die "can't start a workflow on a branch with a quote or a backslash in its name" ;;
esac
[ -n "$(git -C "$ROOT" branch -r --list "origin/$branch")" ] || die "the branch $branch isn't on GitHub yet: push it first"

before=$(newest_run "$TOOLCHAIN_WORKFLOW" "event=workflow_dispatch" || true)
say "Starting the Toolchain workflow of $SLUG on $branch"
gh_api "/actions/workflows/$TOOLCHAIN_WORKFLOW/dispatches" -X POST -H "Content-Type: application/json" \
	-d "{\"ref\":\"$branch\",\"inputs\":{\"force\":\"$force\"}}" >/dev/null 2>"$TMP/api.err" ||
	die "GitHub didn't start it ($(cat "$TMP/api.err")): the token needs Actions: read and write, and $branch on GitHub must hold .github/workflows/$TOOLCHAIN_WORKFLOW"

waited=0
until RUN_ID=$(newest_run "$TOOLCHAIN_WORKFLOW" "event=workflow_dispatch") && [ -n "$RUN_ID" ] &&
	[ "$RUN_ID" != "$before" ]; do
	[ "$waited" -lt 120 ] || die "the run didn't appear within 2 minutes: see https://github.com/$SLUG/actions"
	sleep 4
	waited=$((waited + 4))
done

tag="toolchain-$(tr -d '[:space:]' <"$ROOT/.xsdk-version" | cut -c1-7)"
if watch_run "$RUN_ID"; then
	notify "$REPO: toolchain ready" "The release $tag is published; builds can use it now. $RUN_URL"
	say "The release $tag is ready: https://github.com/$SLUG/releases/tag/$tag"
else
	notify "$REPO: toolchain failed" "The Toolchain workflow ended as $RUN_CONCLUSION. $RUN_URL"
	die "the Toolchain workflow ended as $RUN_CONCLUSION: $RUN_URL"
fi
