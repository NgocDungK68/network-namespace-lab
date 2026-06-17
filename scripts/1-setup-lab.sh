#!/usr/bin/env bash
set -e

sudo ip netns del ns-a 2>/dev/null || true
sudo ip netns del ns-b 2>/dev/null || true
sudo ip netns del ns-router 2>/dev/null || true

sudo ip netns add ns-a
sudo ip netns add ns-b
sudo ip netns add ns-router

sudo ip -n ns-a link set lo up
sudo ip -n ns-b link set lo up
sudo ip -n ns-router link set lo up

sudo ip link add veth-a type veth peer name veth-ra
sudo ip link add veth-b type veth peer name veth-rb

sudo ip link set veth-a netns ns-a
sudo ip link set veth-ra netns ns-router
sudo ip link set veth-b netns ns-b
sudo ip link set veth-rb netns ns-router

sudo ip -n ns-a link set veth-a name eth0
sudo ip -n ns-b link set veth-b name eth0
sudo ip -n ns-router link set veth-ra name r-a
sudo ip -n ns-router link set veth-rb name r-b

sudo ip -n ns-a addr add 10.10.1.2/24 dev eth0
sudo ip -n ns-router addr add 10.10.1.1/24 dev r-a
sudo ip -n ns-router addr add 10.10.2.1/24 dev r-b
sudo ip -n ns-b addr add 10.10.2.2/24 dev eth0

sudo ip -n ns-a link set eth0 up
sudo ip -n ns-router link set r-a up
sudo ip -n ns-router link set r-b up
sudo ip -n ns-b link set eth0 up

sudo ip -n ns-a route add default via 10.10.1.1
sudo ip -n ns-b route add default via 10.10.2.1

sudo ip netns exec ns-router sysctl -w net.ipv4.ip_forward=1

sudo ip netns exec ns-router iptables -P FORWARD DROP
sudo ip netns exec ns-router iptables -A FORWARD -i r-a -o r-b -j ACCEPT
sudo ip netns exec ns-router iptables -A FORWARD -i r-b -o r-a -j ACCEPT

sudo ip netns exec ns-router iptables -t nat -A POSTROUTING \
  -s 10.10.1.0/24 -o r-b -j MASQUERADE

echo "Lab setup completed."