#!/bin/bash

# Expose the service port before running

# Usage: ./run-test.sh <test_file.js> <log_name>

TEST_FILE="$1"
LOG_NAME="$2"

if [ -z "$TEST_FILE" ] || [ -z "$LOG_NAME" ]; then
    echo "Usage: ./run-test.sh <test_file.js> <log_name>"
    echo "Example: ./run-test.sh incr_test.js incr-results"
    exit 1
fi

if [ ! -f "$TEST_FILE" ]; then
    echo "Error: $TEST_FILE not found"
    exit 1
fi

# Ensure the logs directory exists
mkdir -p logs

LOG_FILE="logs/${LOG_NAME}-monitoring.log"
K6_FILE="logs/${LOG_NAME}-results.json"

echo "Running: $TEST_FILE"
echo "Monitoring log: $LOG_FILE"
echo "K6 results: $K6_FILE"

# Start monitoring in the background
(
    while true; do
        echo "===== $(date '+%Y-%m-%d %H:%M:%S') ====="

        echo "===== HPA ====="
        kubectl get hpa analytics-hpa -n acit3495

        echo "===== ANALYTICS PODS ====="
        kubectl get pods -n acit3495 -l app=analytics-service

        echo "===== CPU AND MEMORY ====="
        kubectl top pods -n acit3495

        echo ""
        sleep 5
    done
) > "$LOG_FILE" 2>&1 &

MONITOR_PID=$!

trap 'kill "$MONITOR_PID" 2>/dev/null' EXIT INT TERM

# Run k6
k6 run "$TEST_FILE" --summary-export="$K6_FILE"

echo "Test completed!"
echo "Monitoring saved to $LOG_FILE"
echo "K6 results saved to $K6_FILE"