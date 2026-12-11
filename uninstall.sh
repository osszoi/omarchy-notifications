#!/bin/bash
# Back to stock omarchy.notifications. history.json and quiet.json are shared, so
# nothing is lost (stock just drops the images we kept in history).

set -euo pipefail

REPO_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
PLUGIN_ID=eduardo.notifications
PLUGIN_DIR=$HOME/.config/omarchy/plugins/$PLUGIN_ID

omarchy plugin disable "$PLUGIN_ID" || true
"$REPO_DIR/bin/eduardo-notifications-hypr" remove >/dev/null || true
[[ -L $PLUGIN_DIR ]] && rm "$PLUGIN_DIR"
echo "omarchy.notifications is back. Settings stay in ~/.config/omarchy/notifications.json"
