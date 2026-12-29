# SPDX-License-Identifier: GPL-3.0-or-later
"""Master the original Sound recording session for the native menu.

The editable game assets are tracked. This optional script is needed only
when re-editing the local source recordings, not for building the game.
"""
from pathlib import Path
import os
import subprocess
import numpy as np
from scipy import signal
from scipy.io import wavfile

BASE=Path(__file__).resolve().parents[1]
SOURCE=BASE/"local"
TARGET=BASE/"native/menu_audio"
RATE=48000
KEYS={"tiger":"F-20","fulcrum":"MiG-29A","eagle":"F-15C","finch":"J-7G","canard":"J-10A",
      "finback":"J-8I","chingkuo":"F-CK-1A","river":"B737-800","arrow":"F-5A",
      "gale":"J-12","meridian":"Trident-1E","snowlight":"Tu-154","pole":"A340-313","strato":"B-52H",
      "cumulus":"Lightning-F6","azur":"Mirage-2000-5","antei":"An-22"}


def read(name):
    rate,x=wavfile.read(SOURCE/(name+".wav"))
    assert rate==RATE and x.dtype==np.int16 and x.ndim==2
    return x.astype(np.float64)/32768.


def store(path,x):
    wavfile.write(path,RATE,(np.clip(x,-1.,1.)*32767).round().astype('<i2'))


def filter_(x,low,high):
    return signal.sosfiltfilt(signal.butter(3,(low,high),btype="bandpass",fs=RATE,output="sos"),x,axis=0)


def music(only=()):
    folder=SOURCE/"masters"
    folder.mkdir(exist_ok=True)
    for name,unit in KEYS.items():
        if only and unit not in only:continue
        samples=filter_(read(name+"_theme"),23.,18660.)
        # Crossfade on the matched opening and closing pad, preserving the
        # natural succession of the original recorded sections.
        blend={"tiger":2.88,"fulcrum":2.72,"eagle":2.27,"finch":2.17,"canard":2.39}.get(name,2.75)
        overlap=int(blend*RATE)
        t=np.linspace(0,np.pi*.5,overlap)[:,None]
        loop=samples[overlap:].copy()
        loop[-overlap:]=samples[-overlap:]*np.cos(t)+samples[:overlap]*np.sin(t)
        loop=np.roll(loop,overlap//2,axis=0)
        # RMS-match aircraft selections without compressing
        # the internal contrasts of any one arrangement.
        loop*=min(.121/np.sqrt(np.mean(loop**2)),.86/np.max(abs(loop)))
        temp=folder/(unit+".wav")
        store(temp,loop)
        ff=os.environ.get("FFMPEG") or (SOURCE/"ff.txt").read_text(encoding="utf-8-sig").strip()
        target=TARGET/(unit+".ogg")
        subprocess.run([ff,"-v","error","-y","-i",str(temp),"-codec:a","libvorbis","-q:a","5",
                        "-map_metadata","-1",str(target)],check=True)
        print(unit,round(len(loop)/RATE,2),round(20*np.log10(np.sqrt(np.mean(loop*loop))),2),
              'dB RMS',round(abs(loop[-1]-loop[0]).max(),6),'edge')


def cues():
    raw=read("switch_chimes").mean(axis=1)
    mechanical=read("mechanical").mean(axis=1)
    def crop(x,time,duration):
        y=x[round(time*RATE):round((time+duration)*RATE)].copy()
        y[:47]*=np.linspace(.0,1.,47)
        y[-494:]*=np.linspace(1.,0.,494)
        return y/np.max(abs(y))
    pip=crop(raw,.042,.119)
    latch=crop(raw,2.082,.151)
    off=crop(mechanical,1.04,.217)
    key=crop(mechanical,.063,.226)
    def effect(label,low,high,*events):
        y=np.zeros(int(RATE*.672))
        for part,at,speed,gain in events:
            buf=signal.resample(part,round(len(part)/speed))
            j=round(at*RATE)
            y[j:j+len(buf)]+=buf*gain
        y=filter_(y,low,high)
        y=y[:np.flatnonzero(abs(y)>.00022)[-1]+422]
        y[-409:]*=np.linspace(1.,0.,409)
        y*=min(1.,.81/np.max(abs(y)))
        store(TARGET/(label+".wav"),y)
        return np.r_[y,np.zeros(int(.326*RATE))]
    outputs=[
        effect("focus",620,8810,(latch,.0,1.36,.32)),
        effect("choose",132,12480,(key,.0,1.21,.617),(pip,.017,1.36,.18)),
        effect("confirm",116,12820,(latch,.0,.946,.663),(pip,.015,.952,.377),(pip,.095,1.393,.238)),
        effect("return",91,8210,(off,.0,1.067,.58),(pip,.028,.709,.24)),
        effect("denied",201,5510,(pip,.0,.492,.661),(pip,.131,.47,.518),(latch,.032,.721,.41)),
        effect("connect",97,11580,(latch,.0,1.1,.42),(pip,.001,1.062,.57),(pip,.083,1.674,.318)),
        effect("unplug",83,7620,(off,.0,.927,.55),(pip,.0,.946,.482),(pip,.12,.576,.49)),
        effect("arm",122,9920,(off,.0,1.19,.633),(latch,.121,.851,.464)),
        effect("pause",97,7160,(latch,.0,.7,.63),(pip,.017,.67,.232))]
    store(SOURCE/"cue-check.wav",np.concatenate(outputs))


if __name__=="__main__":
    TARGET.mkdir(exist_ok=True)
    cues()
    music()
