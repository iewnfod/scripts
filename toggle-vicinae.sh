#!/bin/sh

vicinae state open
if [ $? -eq 0 ]; then
    vicinae close
else
    vicinae open
fi
