#!/bin/bash
# Gets the newest DesktopPet from GitHub, builds it and puts it where APP is. "Update and Restart" runs this, and reads
# the lines that start with "@@" to know how far it is. Nothing here may wait for an answer: nobody is there to give it.
#   update.sh APP FOLDER [REPO_URL] [BRANCH]
# FOLDER keeps what was downloaded, so the next update only gets what changed. It can be deleted at any time.
set -euo pipefail
APP=$1 FOLDER=$2 URL=${3:-https://github.com/akshirepo/desktoppet.git} BRANCH=${4:-main}
exec </dev/null
export GIT_TERMINAL_PROMPT=0 GIT_ASKPASS=/usr/bin/false GIT_SSH_COMMAND="ssh -o BatchMode=yes -o ConnectTimeout=20"
echo "== $(date) updating $APP"
case "$APP" in *.app) ;; *) echo "not replacing $APP"; exit 1 ;; esac
case "$FOLDER" in */DesktopPet/Source) ;; *) echo "not using $FOLDER"; exit 1 ;; esac

echo "@@ tools"
# Without them /usr/bin/git and swift only open a dialog that offers to install them.
xcode-select -p
if [ -z "${DEVELOPER_DIR:-}" ] && [ -d /Library/Developer/CommandLineTools ]; then export DEVELOPER_DIR=/Library/Developer/CommandLineTools; fi
xcrun --find git
xcrun --find swift

echo "@@ download"
# Always this folder's own repository: left to look for one, git could find another further up and reset that.
repo() { git --git-dir="$FOLDER/.git" --work-tree="$FOLDER" "$@"; }
# Your own git settings can turn a plain download into one that waits for you: GitHub over SSH with a key to touch, a
# window that asks for a password. So it goes without them, and only tries with them (a proxy, say) when that fails.
plain() { GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 "$@"; }
# Gives up when next to nothing comes in for half a minute.
get() { repo -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=30 fetch --progress --no-tags --depth 1 "$URL" "$BRANCH"; }
download() {
  mkdir -p "$FOLDER" && { [ -d "$FOLDER/.git" ] || plain repo init -q; } && { plain get || get; } &&
    plain repo -C "$FOLDER" reset -q --hard FETCH_HEAD
}
if ! download; then
  # Offline: keep what's there. GitHub answers, so it's the folder that's broken: start over with an empty one.
  plain git ls-remote --exit-code "$URL" "$BRANCH" || git ls-remote --exit-code "$URL" "$BRANCH"
  echo "starting over with an empty folder"
  rm -rf "${FOLDER:?}"
  download
fi
cd "$FOLDER"
NEW=$(repo rev-parse HEAD)
echo "got $NEW"

echo "@@ build"
DP_COMMIT=$NEW ./scripts/bundle.sh

echo "@@ install"
codesign --verify build/DesktopPet.app
rm -rf "$APP.new" "$APP.old"
ditto build/DesktopPet.app "$APP.new"
mv "$APP" "$APP.old"
mv "$APP.new" "$APP" || { mv "$APP.old" "$APP"; exit 1; }
rm -rf "$APP.old"
[ "$(plutil -extract DPCommit raw "$APP/Contents/Info.plist")" = "$NEW" ]
# The download is worth keeping, and what's compiled makes the next one quicker. The rest is made again from those.
find . -mindepth 1 -maxdepth 1 ! -name .git ! -name .build -exec rm -rf {} +
echo "@@ done"
