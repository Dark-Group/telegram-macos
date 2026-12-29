#!/bin/sh
set -eu

scripts_dir=$(CDPATH= cd "$(dirname "$0")" && pwd)
ios="$scripts_dir/../submodules/telegram-ios"
patch="$scripts_dir/telegram-ios-macos.patch"
assistant_patch="$scripts_dir/assistant-core.patch" # ASSISTANT-HOOK
engine="$ios/third-party/mtproto-engine"
engine_revision=f2807beb89bc0d33dd4613a1d6297fa1096f7362

if [ ! -f "$ios/submodules/TelegramCore/Package.swift" ] || [ ! -e "$engine/.git" ]; then
    printf '%s\n' 'Initialize Telegram-iOS with git submodule update --init --recursive before preparing the macOS build.' >&2
    exit 1
fi

remove_assistant_patch() { # ASSISTANT-HOOK
    if git -C "$ios" apply --reverse --check "$assistant_patch" 2>/dev/null; then
        git -C "$ios" apply --reverse --whitespace=nowarn "$assistant_patch"
    elif [ -e "$ios/submodules/TelegramCore/Sources/State/AssistantMessageHook.swift" ]; then
        printf '%s\n' 'The core has another version of assistant-core.patch. Reverse that version first: git -C submodules/telegram-ios apply --reverse <old patch>. If the other core files are already clean, delete AssistantMessageHook.swift in TelegramCore/Sources/State instead.' >&2
        exit 1
    fi
}

case "$#:${1-}" in
    0:) ;;
    1:--reverse)
        remove_assistant_patch # ASSISTANT-HOOK
        if ! git -C "$ios" apply --check "$patch" 2>/dev/null; then
            git -C "$ios" apply --reverse --whitespace=nowarn "$patch"
        fi
        exit 0
        ;;
    *)
        printf 'Usage: %s [--reverse]\n' "$0" >&2
        exit 2
        ;;
esac

remove_assistant_patch # ASSISTANT-HOOK
if ! git -C "$ios" apply --reverse --check "$patch" 2>/dev/null; then
    git -C "$ios" apply --whitespace=nowarn "$patch"
fi
git -C "$ios" apply --whitespace=nowarn "$assistant_patch" # ASSISTANT-HOOK

if [ "$(git -C "$engine" rev-parse HEAD)" != "$engine_revision" ]; then
    if ! git -C "$engine" cat-file -e "$engine_revision^{commit}" 2>/dev/null; then
        git -C "$engine" fetch --no-tags --depth=1 https://github.com/TelegramMessenger/mtproto-engine "$engine_revision"
    fi
    git -C "$engine" switch --quiet --detach "$engine_revision"
fi
