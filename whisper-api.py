#!/usr/bin/env python3
"""
Whisper Transcription API
Provides HTTP endpoint for audio transcription using whisper.cpp
"""

from flask import Flask, request, jsonify
import subprocess
import tempfile
import os

app = Flask(__name__)

WHISPER_MODEL = os.environ.get('WHISPER_MODEL', '/app/models/ggml-small.bin')

@app.route('/health', methods=['GET'])
def health():
    """Health check endpoint"""
    return jsonify({'status': 'healthy', 'model': WHISPER_MODEL})

@app.route('/transcribe', methods=['POST'])
def transcribe():
    """
    Transcribe audio file
    Expects: multipart/form-data with 'audio' file
    Returns: JSON with 'text' field
    """
    if 'audio' not in request.files:
        return jsonify({'error': 'No audio file provided'}), 400

    audio_file = request.files['audio']

    if audio_file.filename == '':
        return jsonify({'error': 'Empty filename'}), 400

    try:
        # Save uploaded file temporarily
        with tempfile.NamedTemporaryFile(delete=False, suffix=os.path.splitext(audio_file.filename)[1]) as input_tmp:
            audio_file.save(input_tmp.name)
            input_path = input_tmp.name

        # Convert to WAV (16kHz mono)
        with tempfile.NamedTemporaryFile(delete=False, suffix='.wav') as wav_tmp:
            wav_path = wav_tmp.name

        # Use ffmpeg to convert
        ffmpeg_cmd = [
            'ffmpeg', '-i', input_path,
            '-ar', '16000',
            '-ac', '1',
            '-f', 'wav',
            wav_path,
            '-y',
            '-loglevel', 'error'
        ]

        result = subprocess.run(ffmpeg_cmd, capture_output=True, text=True)
        if result.returncode != 0:
            return jsonify({'error': f'Audio conversion failed: {result.stderr}'}), 500

        # Run whisper-cli
        whisper_cmd = [
            'whisper-cli',
            '-m', WHISPER_MODEL,
            '-f', wav_path,
            '--no-timestamps',
            '-np'
        ]

        result = subprocess.run(whisper_cmd, capture_output=True, text=True, timeout=120)

        if result.returncode != 0:
            return jsonify({'error': f'Transcription failed: {result.stderr}'}), 500

        # Extract transcription text
        text = result.stdout.strip()

        return jsonify({'text': text})

    except subprocess.TimeoutExpired:
        return jsonify({'error': 'Transcription timeout'}), 504
    except Exception as e:
        return jsonify({'error': str(e)}), 500
    finally:
        # Cleanup temp files
        try:
            if 'input_path' in locals():
                os.unlink(input_path)
            if 'wav_path' in locals():
                os.unlink(wav_path)
        except:
            pass

if __name__ == '__main__':
    app.run(host='0.0.0.0', port=8080)
