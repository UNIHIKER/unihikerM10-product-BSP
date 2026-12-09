#!/bin/bash
deb_dir=$(cd $(dirname $0);pwd)
echo $deb_dir

mkdir $deb_dir/out
dpkg --build $deb_dir/pyboard-lcd   $deb_dir/out/pyboard-lcd-0.9.deb
dpkg --build $deb_dir/pyboard-audio $deb_dir/out/pyboard-audio-0.2.deb
dpkg --build $deb_dir/pyboard-battery   $deb_dir/out/pyboard-battery-0.1.deb
dpkg --build $deb_dir/unihiker-brightness   $deb_dir/out/unihiker-brightness-0.1.deb
