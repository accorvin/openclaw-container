#!/usr/bin/env python3
"""
Whisper Transcription API
Provides HTTP endpoint for audio transcription using whisper.cpp
Includes OpenAI-compatible /v1/audio/transcriptions endpoint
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

def _transcribe_audio(audio_file):
    """Common transcription logic"""
    if audio_file.filename == '':
        return {'error': 'Empty filename'}, 400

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
            return {'error': f'Audio conversion failed: {result.stderr}'}, 500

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
            return {'error': f'Transcription failed: {result.stderr}'}, 500

        # Extract transcription text
        text = result.stdout.strip()

        return {'text': text}, 200

    except subprocess.TimeoutExpired:
        return {'error': 'Transcription timeout'}, 504
    except Exception as e:
        return {'error': str(e)}, 500
    finally:
        # Cleanup temp files
        try:
            if 'input_path' in locals():
                os.unlink(input_path)
            if 'wav_path' in locals():
                os.unlink(wav_path)
        except:
            pass

@app.route('/v1/audio/transcriptions', methods=['POST'])
def transcribe_openai():
    """
    OpenAI-compatible transcription endpoint
    Expects: multipart/form-data with 'file' field
    Returns: JSON with 'text' field
    """
    if 'file' not in request.files:
        return jsonify({'error': 'No audio file provided'}), 400

    audio_file = request.files['file']
    result, status = _transcribe_audio(audio_file)
    return jsonify(result), status

@app.route('/transcribe', methods=['POST'])
def transcribe():
    """
    Legacy transcription endpoint
    Expects: multipart/form-data with 'audio' file
    Returns: JSON with 'text' field
    """
    if 'audio' not in request.files:
        return jsonify({'error': 'No audio file provided'}), 400

    audio_file = request.files['audio']
    result, status = _transcribe_audio(audio_file)
    return jsonify(result), status

if __name__ == '__main__':
    app.run(host='0.0.0.0', port=8080)
