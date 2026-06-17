#!/usr/bin/env bash
set -e

sudo ip netns del ns-a 2>/dev/null || true
sudo ip netns del ns-b 2>/dev/null || true
sudo ip netns del ns-router 2>/dev/null || true

echo "Lab cleanup completed."