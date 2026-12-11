#!/bin/bash

# luaformatter
# https://github.com/Koihik/LuaFormatter?tab=readme-ov-file
find home/.config tests -type f -name "*.lua" -not -path "*/fixtures/runner/broken/*" -print0 | xargs -0 stylua
shfmt -w env.sh
