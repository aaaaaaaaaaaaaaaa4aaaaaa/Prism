## Prism brand palette. Preload this script and read its constants.
extends RefCounted

const VOID := Color("0b0c10")                                 # matte charcoal base
const PANEL := Color(0.078431, 0.086275, 0.105882, 0.92)      # #14161B raised surface @ 92%
const PANEL_SOLID := Color("14161b")
const LINE := Color("262a33")                                 # 1px structural borders
const LINE_HI := Color("3a404c")                              # hovered / focused borders
const CYAN := Color(0.0, 0.941176, 1.0)                       # #00F0FF Electric Cyan
const CYAN_BORDER := Color(0.0, 0.941176, 1.0, 0.25)
const MAGENTA := Color(1.0, 0.164706, 0.521569)               # #FF2A85 Hyper Magenta
const GOLD := Color(1.0, 0.901961, 0.0)                       # #FFE600 Solar Gold
const CRIMSON := Color(1.0, 0.2, 0.294118)                    # #FF334B Crimson Glitch
const ICE := Color(0.956863, 0.968627, 1.0)                   # #F4F7FF Crisp Ice
const STEEL := Color(0.541176, 0.580392, 0.690196)            # #8A94B0 Cool Steel
