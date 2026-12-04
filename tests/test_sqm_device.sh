#!/bin/sh
set -eu
dir=/data/local/tmp/qmsq-test
[ ! -e /var/run/netns/qmsqa ] && [ ! -e /var/run/netns/qmsqb ]
mkdir -p "$dir/config" "$dir/run"
cleanup(){
 for ns in qmsqa qmsqb;do ip netns pids "$ns" 2>/dev/null | xargs -r kill 2>/dev/null || true;ip netns del "$ns" 2>/dev/null || true;done
}
trap cleanup EXIT INT TERM
ip netns add qmsqa;ip netns add qmsqb
ip link add rmnet_data99 type veth peer name qspeer
ip link set rmnet_data99 netns qmsqa;ip link set qspeer netns qmsqb
ip -n qmsqa addr add 198.18.55.1/30 dev rmnet_data99
ip -n qmsqb addr add 198.18.55.2/30 dev qspeer
ip -n qmsqa -6 addr add fd42:5151::1/64 dev rmnet_data99 nodad
ip -n qmsqb -6 addr add fd42:5151::2/64 dev qspeer nodad
ip -n qmsqa link set rmnet_data99 up;ip -n qmsqb link set qspeer up
ip -n qmsqa link set lo up;ip -n qmsqb link set lo up
cat > "$dir/operate.sh" <<'SCRIPT'
#!/bin/sh
set -eu
QM_ROOT=/data/local/tmp/qmsq-test;QM_RUN=$QM_ROOT/run
. "${SQM_TEST_HELPER:-/data/local/tmp/qmsq-native.sh}"
case "$1" in
on) sqm_attach rmnet_data99 5000 9000;;
off) sqm_stop;;
ready) sqm_ready;;
stats) tc -s -j qdisc show dev qmsqup;tc -s -j qdisc show dev qmsqdown;;
foreign)
 tc qdisc add dev rmnet_data99 clsact
 if sqm_attach rmnet_data99 5000 9000;then echo FOREIGN_HOOK_ADOPTED;exit 1;fi
 tc -j qdisc show dev rmnet_data99 | jq -e 'any(.[];.kind=="clsact")' >/dev/null
 tc qdisc del dev rmnet_data99 clsact
 ;;
esac
SCRIPT
ip netns exec qmsqa sh "$dir/operate.sh" foreign
ip netns exec qmsqa sh "$dir/operate.sh" on
ip netns exec qmsqa sh "$dir/operate.sh" ready
ip netns exec qmsqa tc -j filter show dev rmnet_data99 egress > "$dir/filter.json"
ip netns exec qmsqb iperf3 -s -p 15201 > "$dir/server.log" 2>&1 &
sleep 1
ip netns exec qmsqa iperf3 -c 198.18.55.2 -p 15201 -t 5 -J > "$dir/upload.json"
ip netns exec qmsqa iperf3 -c 198.18.55.2 -p 15201 -t 5 -R -J > "$dir/download.json"
ip netns exec qmsqa iperf3 -6 -c fd42:5151::2 -p 15201 -t 4 -J > "$dir/upload6.json"
ip netns exec qmsqa iperf3 -6 -c fd42:5151::2 -p 15201 -t 4 -R -J > "$dir/download6.json"
ip netns exec qmsqa sh "$dir/operate.sh" stats > "$dir/stats.jsonl"
ip netns exec qmsqa sh "$dir/operate.sh" off
! ip -n qmsqa link show qmsqup >/dev/null 2>&1
ip netns exec qmsqa tc -j qdisc show dev rmnet_data99 | jq -e 'all(.[];.kind!="clsact")' >/dev/null
ip netns exec qmsqa sh "$dir/operate.sh" on
ip netns exec qmsqa sh "$dir/operate.sh" ready
ip netns exec qmsqa sh "$dir/operate.sh" off
echo PASS_DEVICE_SQM
