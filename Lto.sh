DST="$HOME/Projeck/Mpv/app/src/main/libs/arm64-v8a"
APK="$HOME/Projeck/Mpv/mpv-arm64-release-signed.apk"
READELF="$HOME/Projeck/Mpv/buildscripts/sdk/android-ndk-r30/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-readelf"

printf "%-55s | %-16s | %-7s | %s\n" "NAMA FILE" "TANGGAL MASUK" "UKURAN" "STATUS BINER"
printf -- "%.0s-" {1..115}; echo ""

for f in $(ls -1t "$DST"/*.so); do
    bn=$(basename "$f")
    dt=$(date -r "$f" "+%Y-%m-%d %H:%M")
    sz=$(du -h "$f" | cut -f1)
    tp=$(file -b "$f" | awk -F', ' '{if ($1 ~ /^ELF/) print $1 ", " $2 ", " $NF; else print $1}')
    printf "%-55s | %-16s | %-7s | %s\n" "$bn" "$dt" "$sz" "$tp"
done

echo ""
echo "Total file: $(ls -1 "$DST"/*.so | wc -l) | Total ukuran: $(du -sh "$DST" | cut -f1)"
echo "Dependensi libmpv.so:"
"$READELF" -d "$DST/libmpv.so" | grep 'NEEDED'

if [ -f "$APK" ]; then
    echo ""
    echo "Isi lib/arm64-v8a di dalam APK:"
    unzip -l "$APK" "lib/arm64-v8a/*.so" | tail -n 3
fi
