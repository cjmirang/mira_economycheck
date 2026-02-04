server_script '@ElectronAC/src/include/server.lua'
client_script '@ElectronAC/src/include/client.lua'
shared_script "@spectrumac/init.lua"

shared_script "@neuron_anticheat/init.lua"
shared_script '@WaveShield/resource/waveshield.lua' --this line was automatically written by WaveShield

fx_version "adamant"

game "gta5"
lua54 "yes"

shared_script "@ox_lib/init.lua"

server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server.lua'
}