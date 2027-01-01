/// The sound of the ring: 60 s that grow from quiet to full, and a loop.
///
/// Two files, as a player can only loop a file from its start.
library;

import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

const _rate = 16000;
const _floor = 0.05; // -26 dB: it can be heard from the start.
const _peak = 32000;
const _beep = 0.12;
const _slot = 0.2;
const _beeps = 4;
const _period = 1.2;
const _pitches = [880.0, 1320.0];

/// The two files.
typedef RingSound = ({File rise, File loop});

/// Where the installer puts them.
final Directory systemSounds = Directory('/usr/local/share/wake-alarm');

/// [seconds] of sound, which grows for [rise] seconds.
Int16List ringSamples(double seconds, {double rise = 0}) {
  final out = Int16List((seconds * _rate).toInt());
  for (var index = 0; index < out.length; index++) {
    final t = index / _rate;
    final gain = t >= rise ? 1.0 : _floor * pow(1 / _floor, t / rise);
    out[index] = (_peak * gain * _tone(t)).round();
  }
  return out;
}

double _tone(double t) {
  final phase = t % _period;
  final slot = phase ~/ _slot;
  if (slot >= _beeps || phase - slot * _slot >= _beep) return 0;
  final angle = 2 * pi * _pitches[slot % 2] * t;
  // This sum is at most 1 / sqrt(2).
  return sqrt2 * (0.75 * sin(angle) + 0.25 * sin(3 * angle));
}

RingSound _in(Directory folder) => (
  rise: File('${folder.path}/ring.wav'),
  loop: File('${folder.path}/ring_loop.wav'),
);

/// Writes both files into [folder].
RingSound writeRing(Directory folder, {double rise = 60, double loop = 20}) {
  final files = _in(folder);
  folder.createSync(recursive: true);
  files.rise.writeAsBytesSync(wavOf(ringSamples(rise, rise: rise)));
  files.loop.writeAsBytesSync(wavOf(ringSamples(loop)));
  return files;
}

/// The files in [installed], else in [own], where they are made if need be.
RingSound ensureRing(Directory installed, Directory own) {
  for (final files in [_in(installed), _in(own)]) {
    if (files.rise.existsSync() && files.loop.existsSync()) return files;
  }
  return writeRing(own);
}

/// [samples] as a WAV file: one channel of 16 bits.
Uint8List wavOf(Int16List samples) {
  final size = samples.length * 2;
  final bytes = ByteData(44 + size);
  void text(int at, String word) {
    for (final (index, unit) in word.codeUnits.indexed) {
      bytes.setUint8(at + index, unit);
    }
  }

  text(0, 'RIFF');
  text(8, 'WAVEfmt ');
  text(36, 'data');
  bytes
    ..setUint32(4, 36 + size, Endian.little)
    ..setUint32(16, 16, Endian.little)
    ..setUint16(20, 1, Endian.little)
    ..setUint16(22, 1, Endian.little)
    ..setUint32(24, _rate, Endian.little)
    ..setUint32(28, _rate * 2, Endian.little)
    ..setUint16(32, 2, Endian.little)
    ..setUint16(34, 16, Endian.little)
    ..setUint32(40, size, Endian.little);
  for (final (index, sample) in samples.indexed) {
    bytes.setInt16(44 + 2 * index, sample, Endian.little);
  }
  return bytes.buffer.asUint8List();
}
