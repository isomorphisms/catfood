#!/bin/sh
# Offline AZ transport. Search sends the body to a file and reads only the
# HTTP status on stdout. Token and price requests still read JSON on stdout.
set -eu
output= format= url= previous=
for arg do
    case "$previous" in
        -o) output=$arg ;;
        -w) format=$arg ;;
        *) case "$arg" in https://*) url=$arg ;; esac ;;
    esac
    previous=$arg
done

case "$url" in
    https://mock/token)
        printf '%s\n' '{"access_token":"test-token","expires_in":3600}'
        exit 0 ;;
    https://mock/catalog/v1/getItems)
        cat <<'JSON'
{"itemsResult":{"items":[{"asin":"B098765432","detailPageURL":"https://www.amazon.com/dp/B098765432?tag=macguyver03-20","offersV2":{"listings":[{"price":{"money":{"amount":12.34,"currency":"USD"}}}]}}]}}
JSON
        exit 0 ;;
    'https://www.amazon.com/s?k=small%20useful%20book'|'https://www.amazon.com/s?k=catfood%20contract') ;;
    *) echo 'unexpected offline AZ request' >&2; exit 22 ;;
esac

[ -n "$output" ] && [ "$format" = '%{http_code}' ] ||
    { echo 'expected curl -o FILE -w %{http_code}' >&2; exit 93; }
case " $* " in *' --fail-with-body '*) ;; *) exit 94 ;; esac
status=${CATFOOD_AZ_STATUS:-200}
case "$status" in
    000) printf 000; exit 7 ;;
    [1-5][0-9][0-9]) ;;
    *) exit 95 ;;
esac
case "$url" in
    *small%20useful%20book)
        printf '%s\n' '<div data-asin="B098765432"></div><div data-asin="B098765432"></div>' > "$output" ;;
    *) cat "$CATFOOD_AZ_PAGE" > "$output" ;;
esac
printf '%s' "$status"
if [ "$status" -ge 400 ]; then exit 22; fi
