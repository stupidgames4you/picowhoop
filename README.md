# iloader with Apple Health

An unofficial build of [iloader](https://github.com/nab138/iloader) by nab138 (MIT),
for one app. iloader installs an app without asking Apple for the Health
capability, so iOS never shows the Health permission. `patch.py` asks for it when
installing PicoWhoop and stops if Apple's profile comes back without it.
Not affiliated with or endorsed by the iloader project.
