#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-only
"""Reference model of the SID -> SN76489 conversion the BBC music player does every 50 Hz frame (the 6502 version is
rad-tools c64-on-bbc/hal/sidsn.s, which platform/bbc/music.s includes; tools/music_conv_test.py checks it against this, write for
write).  The model itself is rad-tools c64-on-bbc/sidsn.py, shared with Altered Beast: this file adds the level songs' gain.

Input: the 25 SID registers the (translated) C64 player leaves in its shadow registers.  Output: the SN76489 register writes.
What it keeps and what it cannot:
  * notes: pitch is the SID frequency register F (PAL clock, which is what the song data's note table is tuned for: A4 = 440.09 Hz)
    converted to the SN's 10-bit period N = K / F  (K = 125000 * 2^24 / 985248).  Vibrato and slides are in F, so they survive.
    The SN cannot go below 122 Hz (N = 1023): lower notes are folded up whole octaves (a bass line sounds an octave or two higher).
  * loudness: the SID envelope (ADSR, gate) is followed with a linear 16-bit level; the SN has 16 attenuation steps of 2 dB.
    Attack/decay/release times are the SID datasheet's; the real chip's decay is not linear - listen and tune.
  * waveform: everything except noise is a square wave.  A voice with the noise waveform drives the SN's noise channel instead
    (white noise, one of three fixed rates picked from F); with two noise voices the louder wins.  No ring modulation.
  * filter: not modelled, except that a noise voice the song routes through the SID's low-pass filter (reg 23 bit n and reg 24 bit 4:
    the level songs' drum voice) is a low thump on the C64, not hiss: it gets the lowest SN noise rate and FILT_ATT steps less loudness.
  * gain: the level songs (0-3) are mixed about 10 dB lower than the title tune; they are played LEVEL_GAIN attenuation steps louder.
Also writes build/data/sidsn.inc (tables for the 6502 code).
usage: music_conv.py [out dir]"""
import os, sys
R = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(R, 'tools'))
import radtools                     # rad-tools: c64-on-bbc/sidsn.py (the model and its tables)
radtools.use('c64-on-bbc')
import sidsn
from sidsn import CLOCK, K, ATK_MS, DR_MS, step, ATK, DR, FILT_ATT, THR, QT, period, attenuation, Conv   # Conv(gain)

LEVEL_GAIN = 4                      # attenuation steps (2 dB each) taken off the level songs' sound

def write_tables(o):
    sidsn.write_tables(o, ['MC_LEVEL_GAIN = %d' % LEVEL_GAIN])

if __name__ == '__main__':
    write_tables(sys.argv[1] if len(sys.argv) > 1 else os.path.join(R, 'build', 'data'))
    print('K =', K, ' THR =', THR, ' period(7494)=', period(7494), '(A4 should be', round(125000 / 440), ')')
