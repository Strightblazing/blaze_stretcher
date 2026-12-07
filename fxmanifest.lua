fx_version 'cerulean'
game 'gta5'
lua54 'yes'

name 'blaze_stretcher'
author 'Humble RP - Blaze suite'
description 'Blaze Stretcher - ONX animated gurney handling for any ambulance'
version '1.0.0'

shared_scripts {
    '@ox_lib/init.lua',
    'config.lua',
    'shared/utils.lua',
    'shared/medical.lua',
}

client_scripts {
    'client/bridge.lua',
    'client/main.lua',
    'client/push.lua',
    'client/patient.lua',
    'client/ambulance.lua',
    'client/positioner.lua',
    'client/bed.lua',
    'client/targets.lua',
    'client/debug.lua',
}

server_scripts {
    'server/bridge.lua',
    'server/main.lua',
}

dependencies {
    'ox_lib',
    'ox_target',
}
