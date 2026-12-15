#!/bin/bash
# Tests bin/runpod against a stand-in runpodctl, so nothing here reaches
# Runpod. The stand-in logs every call and the update-check switch it saw.
#
#   bash tests/helper.test.sh

set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin" "$work/home"

cat >"$work/bin/runpodctl" <<'FAKE'
#!/bin/bash
echo "$* | nocheck=${RUNPOD_NO_UPDATE_CHECK:-}" >>"$FAKE_DIR/calls"
case "$1" in
user) name=user ;;
pod)
  case "$2" in
  get) name=pod-get-$3 ;;
  stop | start) name=pod-$2-$3 ;;
  *) name=pods ;;
  esac
  ;;
network-volume) name=volumes ;;
serverless) [[ " $* " == *" --include-workers "* ]] && name=workers || name=endpoints ;;
global-volume) name=globals ;;
billing) name=bill-$2 ;;
gpu) name=gpus ;;
esac
[[ -e $FAKE_DIR/$name.err ]] && { cat "$FAKE_DIR/$name.err" >&2; exit 1; }
cat "$FAKE_DIR/$name"
FAKE
chmod +x "$work/bin/runpodctl"
ln -s "$(command -v jq)" "$work/bin/jq"

export FAKE_DIR=$work HOME=$work/home PATH="$work/bin:/usr/bin:/bin"
unset XDG_STATE_HOME

failures=0
check() {
  if [[ $2 == "$3" ]]; then
    echo "ok   $1"
  else
    echo "FAIL $1: expected [$3], got [$2]"
    failures=$((failures + 1))
  fi
}
reset() {
  rm -f "$work"/calls "$work"/*.err
  printf '%s' '{"clientBalance":12.5,"currentSpendPerHr":0.69,"email":"someone@example.com","id":"user_x","spendLimit":80}' >"$work/user"
  printf '%s' '[{"id":"p1","name":"train","runtimeStatus":"running","costPerHr":0.69}]' >"$work/pods"
  printf '%s' '[{"id":"e1","name":"whisper","workersMin":0,"workersMax":3,"gpuTypeIds":["NVIDIA GeForce RTX 4090"],"idleTimeout":5,"scalerType":"QUEUE_DELAY","scalerValue":4,"template":{"env":{"HF_TOKEN":"secret"}}}]' >"$work/endpoints"
  printf '%s' '[{"id":"e1","name":"whisper","workers":[{"id":"w1","status":"RUNNING","gpuTypeId":"NVIDIA GeForce RTX 4090","uptimeSeconds":120,"image":"dropped"}]}]' >"$work/workers"
  printf '%s' '[{"id":"g1","name":"datasets","createdAt":"2026-12-01T10:00:00Z","createdByUserId":"user_x"}]' >"$work/globals"
  printf '%s' '[{"id":"v1","name":"models","size":100,"dataCenterId":"EU-RO-1","type":"STANDARD","extra":"dropped"}]' >"$work/volumes"
  today=$(date -u +%Y-%m-%d)
  # first: the 1st of this month. before: a day of last month, which the
  # charts draw but the month totals leave out.
  first=$(date -u +%Y-%m-01)
  before=$(date -u -d "$first -1 day" +%Y-%m-%d)
  printf '%s' '[{"podId":"p1","startTime":"'"$first"'T00:00:00Z","totalAmount":1.5},{"podId":"p1","startTime":"'"$first"'T00:00:00Z","totalAmount":0.5},{"podId":"p1","startTime":"'"$today"'T00:00:00Z","totalAmount":0.5},{"podId":"p1","startTime":"'"$before"'T00:00:00Z","totalAmount":9}]' >"$work/bill-pods"
  printf '%s' '[]' >"$work/bill-serverless"
  printf '%s' '[{"startTime":"'"$first"'T00:00:00Z","totalAmount":0.25}]' >"$work/bill-network-volume"
  printf '%s' '[{"displayName":"RTX 4090","gpuId":"x","memoryInGb":24,"communityPricePerHr":0.34,"securePricePerHr":0.89,"stockStatus":"Low","available":true,"dataCenterAvailability":[1,2]}]' >"$work/gpus"
}

reset
out=$("$here/bin/runpod" summary)
check "summary succeeds" "$?" 0
check "balance passes through" "$(jq -c .data.balance <<<"$out")" 12.5
check "pods pass through" "$(jq -c '.data.pods[0].name' <<<"$out")" '"train"'
check "endpoints pass through" "$(jq -c '.data.endpoints | length' <<<"$out")" 1
check "email and id are dropped" "$(grep -c 'someone@example.com\|user_x' <<<"$out")" 0
check "user is read first" "$(head -n 1 "$work/calls" | cut -d'|' -f1)" "user -o json "
check "only read commands run" "$(cut -d' ' -f1-2 "$work/calls" | sort | tr '\n' ';')" "billing network-volume;billing pods;billing serverless;global-volume list;gpu list;network-volume list;pod list;serverless list;serverless list;user -o;"
check "the endpoint template is never asked for" "$(grep -c -- --include-template "$work/calls")" 0
check "endpoints keep only what the panel shows" "$(jq -c '.data.endpoints[0] | del(.workers) | keys' <<<"$out")" '["gpuTypeIds","id","idleTimeout","locations","name","scalerType","scalerValue","workersMax","workersMin"]'
check "workers join their endpoint, without their image" "$(jq -c '.data.endpoints[0].workers' <<<"$out")" '[{"status":"RUNNING","gpuTypeId":"NVIDIA GeForce RTX 4090","uptimeSeconds":120}]'
check "global volumes keep id, name and date" "$(jq -c '.data.globalVolumes' <<<"$out")" '[{"id":"g1","name":"datasets","createdAt":"2026-12-01T10:00:00Z"}]'
since=$(date -u -d '29 days ago' +%Y-%m-%d)
[[ $since < $first ]] || since=$first
check "billing asks from 29 days back, or the 1st if earlier" "$(grep -c -- "--start-time ${since}T00:00:00Z --end-time" "$work/calls")" 3
# On the 1st, first and today are the same day, so its rows add up.
if [[ $first == "$today" ]]; then wantToday=2.75 firstPods=2.5; else wantToday=0.5 firstPods=2; fi
check "month spend adds every kind, this month only" "$(jq -c '[.data.spentMonth, .data.monthPods, .data.monthServerless, .data.monthStorage]' <<<"$out")" '[2.75,2.5,0,0.25]'
check "today counts only today's buckets" "$(jq -c .data.spentToday <<<"$out")" "$wantToday"
check "today is the UTC date" "$(jq -r .data.today <<<"$out")" "$today"
check "each day's rows carry kind, date and pod, the same pod's day added up, last month's too" "$(jq -c '[.data.billDays[] | select(.kind == "storage" or .amount != 0.5)]' <<<"$out")" '[{"kind":"pods","date":"'"$before"'","id":"p1","amount":9},{"kind":"pods","date":"'"$first"'","id":"p1","amount":'"$firstPods"'},{"kind":"storage","date":"'"$first"'","id":"","amount":0.25}]'
check "gpus keep only what the card shows" "$(jq -c '.data.gpus[0] | keys' <<<"$out")" '["available","communityPricePerHr","displayName","gpuId","memoryInGb","securePricePerHr","stockStatus"]' 
check "volumes keep what the card shows, data center under one name" "$(jq -c '.data.volumes[0]' <<<"$out")" '{"id":"v1","name":"models","size":100,"dataCenter":"EU-RO-1","type":"STANDARD"}'
check "update check is off" "$(grep -vc 'nocheck=1' "$work/calls")" 0

reset
printf '%s' '[{"id":"p1","name":"train","runtimeStatus":"running","env":{"HF_TOKEN":"secret"},"gpu":{"id":"x","displayName":"RTX 4090","count":1,"secret":"y"}}]' >"$work/pods"
printf '%s' '[{"serverlessId":"e1","startTime":"'"$first"'T00:00:00Z","totalAmount":0.4}]' >"$work/bill-serverless"
printf '%s' '[{"networkVolumeId":"v1","startTime":"'"$first"'T00:00:00Z","totalAmount":0.3,"standardAmount":0,"highPerformanceAmount":0.3}]' >"$work/bill-network-volume"
printf '%s' '[{"id":"v1","name":"models","size":100,"dataCenterId":"EU-RO-1"}]' >"$work/volumes"
printf '%s' '{"error":"boom","code":"server"}' >"$work/workers.err"
out=$("$here/bin/runpod" summary)
check "a pod keeps only what the panel shows" "$(jq -c '.data.pods[0]' <<<"$out")" '{"id":"p1","name":"train","runtimeStatus":"running","gpu":{"id":"x","displayName":"RTX 4090","count":1}}'
check "serverless spend is tied to its endpoint" "$(jq -c '[.data.billDays[] | select(.kind == "serverless") | .id]' <<<"$out")" '["e1"]'
check "a volume billed as high performance is high performance" "$(jq -r '.data.volumes[0].type' <<<"$out")" HIGH_PERFORMANCE
check "failed workers leave the endpoints, without workers" "$(jq -c '[.data.endpoints[0].name, .data.endpoints[0].workers]' <<<"$out")" '["whisper",null]'

reset
printf '%s' '{"error":"api key not found","code":"no_credentials"}' >"$work/user.err"
out=$("$here/bin/runpod" summary)
check "missing key exits 11" "$?" 11
check "missing key code" "$(jq -r .error.code <<<"$out")" NO_KEY
check "nothing else runs without a key" "$(wc -l <"$work/calls")" 1

reset
printf '%s' '{"error":"api request failed with status 401","code":"unauthorized","status":401}' >"$work/user.err"
check "rejected key code" "$("$here/bin/runpod" summary | jq -r .error.code)" UNAUTHORIZED

reset
printf '%s' '{"error":"boom","code":"server"}' >"$work/pods.err"
out=$("$here/bin/runpod" summary)
check "a failed pod list still shows the balance" "$(jq -c '[.data.balance, .data.pods]' <<<"$out")" '[12.5,null]'

reset
printf '%s' '{"error":"boom","code":"server"}' >"$work/bill-pods.err"
printf '%s' '{"error":"boom","code":"server"}' >"$work/gpus.err"
out=$("$here/bin/runpod" summary)
check "failed billing leaves its part out" "$(jq -c '[.data.monthPods, .data.spentMonth, .data.gpus]' <<<"$out")" '[null,0.25,null]'

reset
for f in pods serverless network-volume; do printf '%s' '{"error":"boom","code":"server"}' >"$work/bill-$f.err"; done
check "no billing at all is null, not zero" "$("$here/bin/runpod" summary | jq -c .data.spentMonth)" null

reset
head -c 3000000 /dev/zero | tr '\0' 'x' >"$work/pods"
out=$("$here/bin/runpod" summary)
check "an oversized pod list is cut and dropped" "$(jq -c '.data.pods' <<<"$out")" null
check "the answer stays small" "$(( ${#out} < 4096 ))" 1

reset
# runpodctl 3.2.0's real answers for one pod, a few minutes after it started:
# the list still says initializing, the pod's own read has it running.
printf '%s' '[{"id":"wwep7uyxq947s6","name":"test","desiredStatus":"RUNNING","runtimeStatus":"initializing","runtimeStatusReason":"awaiting_container","costPerHr":0.24},{"id":"BAD;rm","name":"odd","desiredStatus":"RUNNING","runtimeStatus":"initializing"},{"id":"s1","name":"off","desiredStatus":"EXITED","runtimeStatus":"stopped"}]' >"$work/pods"
printf '%s' '{"id":"wwep7uyxq947s6","desiredStatus":"RUNNING","runtimeStatus":"running","uptimeSeconds":288,"costPerHr":0.24}' >"$work/pod-get-wwep7uyxq947s6"
out=$("$here/bin/runpod" summary)
check "a running pod's own read corrects the list" "$(jq -c '.data.pods[0] | [.runtimeStatus, .uptimeSeconds]' <<<"$out")" '["running",288]'
check "only running pods with clean ids are read on their own" "$(grep -c '^pod get' "$work/calls")" 1
check "an id that is not Runpod's shape is never passed on" "$(grep -c 'BAD' "$work/calls")" 0
check "the odd pod keeps the list's word" "$(jq -c '.data.pods[1].runtimeStatus' <<<"$out")" '"initializing"'

reset
printf '%s' '[{"id":"p2","name":"x","desiredStatus":"RUNNING","runtimeStatus":"initializing"}]' >"$work/pods"
printf '%s' '{"error":"boom","code":"server"}' >"$work/pod-get-p2.err"
out=$("$here/bin/runpod" summary)
check "a failed pod read keeps the list's answer" "$(jq -c '[.data.balance, .data.pods[0].runtimeStatus]' <<<"$out")" '[12.5,"initializing"]'

reset
printf '%s' '{"id":"p1","desiredStatus":"RUNNING"}' >"$work/pod-get-p1"
printf '%s' '{"id":"p1","desiredStatus":"EXITED"}' >"$work/pod-stop-p1"
out=$("$here/bin/runpod" stop p1)
check "stop runs for a running pod" "$(jq -c .data <<<"$out")" '{"id":"p1","action":"stop"}'
check "stop reads the pod first, then stops only it" "$(cut -d'|' -f1 "$work/calls" | tr '\n' ';')" "pod get p1 -o json ;pod stop p1 -o json ;"

reset
printf '%s' '{"id":"p1","desiredStatus":"EXITED"}' >"$work/pod-get-p1"
out=$("$here/bin/runpod" stop p1)
check "a pod already stopped is not stopped again" "$(jq -r .error.code <<<"$out")" WRONG_STATE
check "and nothing is sent" "$(grep -c '^pod stop' "$work/calls")" 0

reset
printf '%s' '{"id":"p1","desiredStatus":"EXITED"}' >"$work/pod-get-p1"
printf '%s' '{"error":"failed to start pod: this token does not grant pods:write","code":"forbidden","status":403}' >"$work/pod-start-p1.err"
check "a read-only key says so" "$("$here/bin/runpod" start p1 | jq -r .error.code)" READ_ONLY

reset
printf '%s' '{"error":"failed to get pod: pod not found","code":"not_found","status":404}' >"$work/pod-get-gone1.err"
check "a pod that is gone says so" "$("$here/bin/runpod" stop gone1 | jq -r .error.code)" NOT_FOUND

reset
check "an id that is not Runpod's shape is refused" "$("$here/bin/runpod" stop 'p1;rm -rf' | jq -r .error.code)" USAGE
check "delete is refused" "$("$here/bin/runpod" delete p1 | jq -r .error.code)" USAGE
check "and neither runs anything" "$([[ -e $work/calls ]] && echo ran || echo none)" none

reset
check "unknown command is refused" "$("$here/bin/runpod" create p1 | jq -r .error.code)" USAGE
check "and runs nothing" "$([[ -e $work/calls ]] && echo ran || echo none)" none

# Usage comes from Runpod's GraphQL API, through a stand-in curl that keeps
# its command line and what it read on stdin.
cat >"$work/bin/curl" <<'FAKE'
#!/bin/bash
printf '%s\n' "$*" >"$FAKE_DIR/curl-args"
cat >"$FAKE_DIR/curl-stdin"
for a in "$@"; do [[ $a == @* ]] && cp "${a#@}" "$FAKE_DIR/curl-data"; done
cat "$FAKE_DIR/graphql"
FAKE
chmod +x "$work/bin/curl"
reset
rm -f "$work"/curl-*
printf '%s' '[{"id":"p1","name":"train","desiredStatus":"RUNNING","costPerHr":0.69},{"id":"p2","name":"idle","desiredStatus":"EXITED"}]' >"$work/pods"
printf '%s' '{"id":"p1","runtimeStatus":"running","uptimeSeconds":60}' >"$work/pod-get-p1"
printf '%s' '{"data":{"p0":{"id":"p1","runtime":{"container":{"cpuPercent":38,"memoryPercent":22,"extra":1},"gpus":[{"gpuUtilPercent":90,"memoryUtilPercent":60},{"gpuUtilPercent":98,"memoryUtilPercent":80}]}}}}' >"$work/graphql"
out=$(RUNPOD_API_KEY=test_key_1234567890 "$here/bin/runpod" summary)
check "a running pod carries its usage, GPUs averaged" "$(jq -c '.data.pods[0].usage' <<<"$out")" '{"cpu":38,"memory":22,"gpu":94,"gpuMemory":70}'
check "a stopped pod is not asked about" "$(jq -c '.data.pods[1].usage' <<<"$out")" null
check "the query asks only for the running pod" "$(jq -r .query "$work/curl-data" | grep -o 'podId: "[a-z0-9]*"' | tr '\n' ' ')" 'podId: "p1" '
check "the key is never on curl's command line" "$(grep -c test_key_1234567890 "$work/curl-args")" 0
check "it reaches curl on stdin, as a header" "$(grep -c 'header = "Authorization: Bearer test_key_1234567890"' "$work/curl-stdin")" 1
check "only Runpod's API is asked, over HTTPS only" "$(grep -o "https://[^ ]*\|=https" "$work/curl-args" | tr '\n' ' ')" "=https https://api.runpod.io/graphql "
check "the read goes into two hours of history, newest last" "$(jq -c '.data.pods[0].history | [length, .[23], .[22]]' <<<"$out")" '[24,{"cpu":38,"memory":22,"gpu":94,"gpuMemory":70},null]'
check "the history is kept in the state folder" "$(jq -c '.p1 | length' "$work/home/.local/state/yamz8.runpod/usage-history.json")" 1
check "a stopped pod has no history" "$(jq -c '.data.pods[1].history' <<<"$out")" null
printf '%s' '{"p1":{"1":{"cpu":5}},"Bad Id":{"9999999999":{"cpu":1}},"p9":"junk"}' >"$work/home/.local/state/yamz8.runpod/usage-history.json"
out=$(RUNPOD_API_KEY=test_key_1234567890 "$here/bin/runpod" summary)
check "old samples, odd ids and junk are dropped from the file" "$(jq -c 'keys' "$work/home/.local/state/yamz8.runpod/usage-history.json")" '["p1"]'
rm -rf "$work/home/.local/state"
reset
rm -f "$work"/curl-*
printf '%s' '[{"id":"p1","name":"train","desiredStatus":"RUNNING"}]' >"$work/pods"
printf '%s' '{"id":"p1","runtimeStatus":"running"}' >"$work/pod-get-p1"
printf '%s' 'not json' >"$work/graphql"
out=$(RUNPOD_API_KEY=test_key_1234567890 "$here/bin/runpod" summary)
check "an unreadable usage answer still shows the pods, without usage" "$(jq -c '[.data.pods[0].name, .data.pods[0].usage]' <<<"$out")" '["train",null]'
rm -f "$work"/curl-*
out=$(RUNPOD_API_KEY='bad key; rm' "$here/bin/runpod" summary)
check "a key that is not a key is never sent" "$([[ -e $work/curl-args ]] && echo sent || echo none)" none
rm -f "$work"/curl-*
out=$("$here/bin/runpod" summary)
check "without a key, usage is not asked for" "$([[ -e $work/curl-args ]] && echo sent || echo none)" none
rm "$work/bin/curl"

reset
mkdir -p "$work/home/.local/state/yamz8.runpod"
cp "$here/docs/demo-data.json" "$work/home/.local/state/yamz8.runpod/demo.json"
out=$("$here/bin/runpod" summary)
check "demo mode serves the demo file" "$(jq -c .data.balance <<<"$out")" "$(jq -c .data.balance "$here/docs/demo-data.json")"
check "and asks Runpod nothing" "$([[ -e $work/calls ]] && echo ran || echo none)" none
check "demo mode changes nothing" "$("$here/bin/runpod" stop p1 | jq -r .error.code)" DEMO
check "and runs nothing" "$([[ -e $work/calls ]] && echo ran || echo none)" none
printf '{"pods":[]}' >"$work/home/.local/state/yamz8.runpod/demo.json"
check "a demo file that is not a summary is refused" "$("$here/bin/runpod" summary | jq -r .error.code)" ERROR
rm -r "$work/home/.local/state/yamz8.runpod"

PATH="/usr/bin:/bin" HOME=$work/home
check "no runpodctl is reported" "$("$here/bin/runpod" summary | jq -r .error.code)" NO_CLI

((failures == 0)) && echo "all passed" || { echo "$failures failed"; exit 1; }
