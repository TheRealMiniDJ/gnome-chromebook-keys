#!/bin/bash
# Activate running Emote if present; otherwise launch it.
gdbus call --session --dest com.tomjwatson.Emote --object-path /com/tomjwatson/Emote --method org.freedesktop.Application.Activate '{}' >/dev/null 2>&1 && exit 0
exec flatpak run com.tomjwatson.Emote
