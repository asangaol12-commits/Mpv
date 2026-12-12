#!/bin/sh
set -eu

output=
url=
while [ "$#" -gt 0 ]; do
    case "$1" in
        -O)
            shift
            output=$1
            ;;
        -*)
            ;;
        *)
            url=$1
            ;;
    esac
    shift
done

if [ -z "$url" ]; then
    echo "wget-curl: missing URL" >&2
    exit 2
fi

if [ "$output" = "-" ]; then
    exec curl --fail --location --retry 5 --retry-all-errors --retry-delay 2 "$url"
elif [ -n "$output" ]; then
    exec curl --fail --location --retry 5 --retry-all-errors --retry-delay 2 "$url" --output "$output"
else
    exec curl --fail --location --retry 5 --retry-all-errors --retry-delay 2 "$url" --remote-name
fi
