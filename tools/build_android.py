# SPDX-License-Identifier: GPL-3.0-or-later
"""Standalone Android NDK/JDK build. Uses installed SDK tools, no Gradle downloads."""
from argparse import ArgumentParser
from pathlib import Path
from hashlib import sha256
import os
import subprocess
import sys
import tempfile
from zipfile import ZipFile, ZIP_DEFLATED, ZIP_STORED

ROOT=Path(__file__).resolve().parents[1]
ANDROID=ROOT/"android"
TARGETS={"arm64-v8a":"build-arm64","x86_64":"build-x64"}
WIN=sys.platform=="win32"


def run(*args):
    subprocess.run(list(map(str,args)),cwd=ROOT,check=True)


def main():
    p=ArgumentParser(description=__doc__)
    p.add_argument("--sdk",type=Path,default=os.environ.get("ANDROID_SDK_ROOT") or os.environ.get("ANDROID_HOME"))
    p.add_argument("--ndk",type=Path,default=os.environ.get("ANDROID_NDK_HOME"))
    p.add_argument("--jdk",type=Path,default=os.environ.get("JAVA_HOME"))
    p.add_argument("--platform",default="android-36")
    p.add_argument("--build-tools",default="35.0.0")
    p.add_argument("--abi",choices=["all",*TARGETS],default="all")
    p.add_argument("--jobs",type=int,default=4)
    p.add_argument("--skip-native",action="store_true",help="Use already-built libraries for a UI-only change")
    args=p.parse_args()
    if not args.sdk or not args.jdk:p.error("Specify ANDROID_SDK_ROOT and JAVA_HOME")
    sdk=args.sdk.resolve()
    ndk=(args.ndk or sdk/"ndk/28.2.13676358").resolve()
    tools=sdk/"build-tools"/args.build_tools
    jar=sdk/"platforms"/args.platform/"android.jar"
    jdk=args.jdk.resolve()/"bin"
    exe=".exe" if WIN else ""
    strip=ndk/"toolchains/llvm/prebuilt"/("windows-x86_64" if WIN else "darwin-x86_64" if sys.platform=="darwin" else "linux-x86_64")/"bin"/("llvm-strip"+exe)
    output=ROOT/"out"
    output.mkdir(exist_ok=True)
    local=ROOT/"local/android"
    local.mkdir(parents=True,exist_ok=True)
    key=local/"local-debug.keystore"
    if not key.exists():
        run(jdk/("keytool"+exe),"-genkeypair","-keystore",key,"-alias","androiddebugkey",
            "-storepass","android","-keypass","android","-keyalg","RSA","-keysize","2048",
            "-validity","3650","-dname","CN=AirCombat Development, O=AirCombat, C=XX")
    targets=list(TARGETS) if args.abi=="all" else [args.abi]
    if not args.skip_native:
        for abi in targets:
            run("cmake","-S",".","-B",TARGETS[abi],"-G","Ninja","-DCMAKE_BUILD_TYPE=Release",
                "-DCMAKE_TOOLCHAIN_FILE="+str(ndk/"build/cmake/android.toolchain.cmake"),
                "-DANDROID_ABI="+abi,"-DANDROID_PLATFORM=android-28","-DBUILD_TESTING=OFF",
                "-DAIRCOMBAT_BUILD_LAB=OFF")
            run("cmake","--build",TARGETS[abi],"-j",args.jobs,"--target","aircombat_host")
    with tempfile.TemporaryDirectory(prefix="stage-",dir=local) as directory:
        work=Path(directory)
        run("node","tools/bundle.mjs","--native","--out",work/"web")
        run(tools/("aapt2"+exe),"compile","--dir",ANDROID/"res","-o",work/"assets.zip")
        pkg=work/"resources.apk"
        run(tools/("aapt2"+exe),"link","-o",pkg,"-I",jar,"--manifest",ANDROID/"AndroidManifest.xml",
            "-R",work/"assets.zip","--auto-add-overlay")
        classes=work/"classes"
        classes.mkdir()
        boot=os.pathsep.join(map(str,(jar,tools/"core-lambda-stubs.jar")))
        run(jdk/("javac"+exe),"-J-Duser.language=en","-encoding","UTF-8","-source","8","-target","8",
            "-bootclasspath",boot,"-d",classes,*sorted((ANDROID/"src").rglob("*.java")))
        dex=work/"dex"
        dex.mkdir()
        run(jdk/("java"+exe),"-cp",tools/"lib/d8.jar","com.android.tools.r8.D8","--min-api","28",
            "--lib",jar,"--output",dex,*sorted(classes.rglob("*.class")))
        with ZipFile(pkg,"a",compression=ZIP_DEFLATED,compresslevel=6) as apk:
            apk.write(dex/"classes.dex","classes.dex")
            revision=sha256()
            for name,root in [("web",work/"web"),("fdm",ROOT/"data/fdm")]:
                for file in sorted(root.rglob("*")):
                    if not file.is_file():continue
                    path="assets/"+name+"/"+file.relative_to(root).as_posix()
                    apk.write(file,path,compress_type=ZIP_STORED if file.suffix in (".webp",".ogg") else ZIP_DEFLATED)
                    if name=="fdm" or file.name=="strait.acd":
                        revision.update(path.encode())
                        revision.update(file.read_bytes())
            apk.writestr("assets/revision",revision.hexdigest()[:24])
            for abi in targets:
                so="libaircombat_host.so"
                obj=work/(abi+".so")
                run(strip,"--strip-unneeded","-o",obj,ROOT/TARGETS[abi]/so)
                apk.write(obj,"lib/"+abi+"/"+so,compress_type=ZIP_STORED)
        run(tools/("zipalign"+exe),"-P","16","-f","4",pkg,work/"aligned.apk")
        target=output/("AirCombat-"+("universal" if args.abi=="all" else args.abi)+"-debug.apk")
        signer=[jdk/("java"+exe),"-jar",tools/"lib/apksigner.jar"]
        run(*signer,"sign","--ks",key,"--ks-pass","pass:android","--key-pass","pass:android",
            "--v4-signing-enabled","false","--out",target,work/"aligned.apk")
        run(*signer,"verify","--verbose",target)
        run(tools/("zipalign"+exe),"-c","-P","16","4",target)
        print(target,target.stat().st_size,"bytes",sha256(target.read_bytes()).hexdigest())


if __name__=="__main__":
    main()
