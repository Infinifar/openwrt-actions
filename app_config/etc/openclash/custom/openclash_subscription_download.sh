# Sourced in a subshell, keeping the curl wrapper out of other downloads.
subscription_policy=/etc/openclash/custom/openclash_subscription_policy.rb
subscription_profile="/etc/openclash/${CONFIG_PATH##*/}"

subscription_download() {
    subscription_route=direct
    if pidof clash >/dev/null 2>&1; then
        subscription_route=$(ruby -E UTF-8 "$subscription_policy" route "$subscription_profile") || return 1
    fi

    LOG_INFO "Subscription download transport: $subscription_route"
    DOWNLOAD_FILE_CURL "$@"
}

curl() {
    case "$subscription_route" in
        direct)
            ruby -E UTF-8 "$subscription_policy" direct "$@"
            ;;
        node)
            command curl -q --noproxy '' --proxy socks5h://127.0.0.1:17914 "$@"
            ;;
        *)
            return 1
            ;;
    esac
}
