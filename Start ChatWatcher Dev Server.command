#!/bin/zsh
set -e
unsetopt BG_NICE

project_dir=${0:A:h}
server_url="http://192.168.1.104:8003/"
log_dir="$project_dir/.omx/state/chatwatcher-server"
log_file="$log_dir/server.log"

umask 077
mkdir -p "$log_dir"
if /usr/sbin/lsof -nP -iTCP:8003 -sTCP:LISTEN >/dev/null 2>&1; then
    print "Port 8003 is already in use. Check $server_url before starting another server."
    exit 0
fi

/usr/bin/nohup /opt/homebrew/bin/python3 -u "$project_dir/dev_server.py" \
    --bind 192.168.1.104 --port 8003 >>"$log_file" 2>&1 </dev/null &!
server_pid=$!

for attempt in {1..20}; do
    if ! kill -0 "$server_pid" 2>/dev/null; then
        print -u2 "Azeroth Classifieds server could not start. See $log_file."
        tail -n 12 "$log_file" >&2
        exit 1
    fi
    if /usr/bin/curl --noproxy '*' -fsSI --max-time 1 "$server_url" >/dev/null 2>&1; then
        print "Azeroth Classifieds downloads and feedback are available at $server_url"
        print "The server will keep running after this Terminal window closes."
        exit 0
    fi
    sleep 0.25
done

print -u2 "Server process started, but the page did not respond yet. See $log_file."
exit 1
