#!/bin/bash
# Whisper CLI Wrapper
# Proxies whisper CLI calls to whisper-service HTTP API
# Makes OpenClaw think it's talking to whisper.cpp CLI

set -e

AUDIO_FILE=""
OUTPUT_FORMAT="text"

# Parse arguments (whisper CLI format)
while [[ $# -gt 0 ]]; do
    case $1 in
        -f|--file)
            AUDIO_FILE="$2"
            shift 2
            ;;
        -m|--model)
            # Ignore model arg - whisper-service has model baked in
            shift 2
            ;;
        --output-txt|--output-srt|--output-vtt)
            # Ignore output format - we only return text
            shift
            ;;
        --no-timestamps)
            # Ignore - our service doesn't return timestamps
            shift
            ;;
        -np|--no-prints)
            # Ignore - we only print transcription
            shift
            ;;
        *)
            # Ignore unknown args
            shift
            ;;
    esac
done

# Validate audio file provided
if [ -z "$AUDIO_FILE" ]; then
    echo "Error: No audio file specified" >&2
    echo "Usage: whisper -f <audio-file>" >&2
    exit 1
fi

# Validate file exists
if [ ! -f "$AUDIO_FILE" ]; then
    echo "Error: Audio file not found: $AUDIO_FILE" >&2
    exit 1
fi

# Call whisper-service HTTP API
RESPONSE=$(curl -s -X POST \
    -F "audio=@${AUDIO_FILE}" \
    http://whisper-service:8080/transcribe 2>&1)

# Check if curl failed
if [ $? -ne 0 ]; then
    echo "Error: Failed to connect to whisper-service" >&2
    echo "$RESPONSE" >&2
    exit 1
fi

# Extract text from JSON response
TEXT=$(echo "$RESPONSE" | jq -r '.text // empty')

# Check for API errors
if [ -z "$TEXT" ]; then
    ERROR=$(echo "$RESPONSE" | jq -r '.error // "Unknown error"')
    echo "Error: Transcription failed: $ERROR" >&2
    exit 1
fi

# Output transcription (what OpenClaw expects)
echo "$TEXT"
