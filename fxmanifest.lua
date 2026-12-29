fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'az_djdeck'
author 'adamzales with Gemini Neon'
description 'ESX + ox_target + ox_lib + Vue 3 NUI Web Audio Dual-Deck DJ system with multi-room/hybrid interiors, in-game Creator, and YouTube resolver'
version '1.0.1'

ui_page 'html/index.html'

shared_scripts {
    '@ox_lib/init.lua',
    'config.lua',
    'shared/locale.lua',
}

client_scripts {
    'client/main.lua',
    'client/creator.lua',
}

server_scripts {
    'server/creator.lua',
    'server/main.lua',
}

files {
    'html/index.html',
    'html/dj.css',
    'html/dj.js',
    'locales/*.json',
}

dependencies {
    'es_extended',
    'ox_target',
    'ox_lib',
}
