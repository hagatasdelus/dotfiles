#!/usr/bin/env bash

DOMAIN=com.superlogical.rex

if [[ ! -d /Applications/Rex.app ]]; then
    exit 0
fi

defaults write "${DOMAIN}" Workspace.windowTransparencyPercent -int 60
defaults write "${DOMAIN}" Workspace.windowBlurPercent -int 20
defaults write "${DOMAIN}" Workspace.windowBrightnessPercent -int 40

defaults write "${DOMAIN}" Workspace.tabStyle -string vertical
defaults write "${DOMAIN}" Workspace.sidebarPosition -string left

defaults write "${DOMAIN}" Workspace.showsActivePaneBorder -bool true
defaults write "${DOMAIN}" Workspace.activePaneBorderColor -string yellow
defaults write "${DOMAIN}" Workspace.activePaneBorderTransition -string fade

defaults write "${DOMAIN}" Workspace.terminalCopyOnSelect -bool true

defaults write "${DOMAIN}" "interface.splits-focus.autobalance" -bool false
