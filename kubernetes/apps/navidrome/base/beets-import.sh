#!/bin/sh
# The hourly import: MeTube's downloads in /media/inbox -> tagged files in /media/library.
set -u
BEET="beet -c /etc/beets/config.yaml"
mkdir -p /media/inbox /media/library

# Nothing to do: no audio in the inbox.
if [ -z "$(find /media/inbox -type f ! -name '.*' | head -1)" ]; then
  echo "inbox is empty"
  exit 0
fi

# 1. Each folder as a release (MeTube saves one folder per download; a playlist is one
#    folder): a single, an EP or a whole album that MusicBrainz knows.
$BEET import /media/inbox

# 2. What is left, track by track (a song from an album, without the rest of the album).
$BEET import -s /media/inbox

# 3. Tidy up: folders the imports emptied.
find /media/inbox -mindepth 1 -type d -empty -delete

left=$(find /media/inbox -type f ! -name '.*' | wc -l)
echo "left in the inbox (no confident match): $left"
find /media/inbox -type f ! -name '.*' | sed 's|^|  |'
exit 0
