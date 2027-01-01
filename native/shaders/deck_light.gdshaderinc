// SPDX-License-Identifier: GPL-3.0-or-later
// Light below a closed layer of cloud, over that below the overcast that the grey
// sky was drawn for. See deck_light.gd. Cell of the weather map, its cover, and the
// part of the layer overhead. deck has the loss per metre and the drawn overcast.
float deck_passed(vec2 deck,vec4 cell,float cover,float overhead){
    return deck.y/(1.+deck.x*cover*overhead*max(80.,cell.g*15300.-cell.r*5100.));
}
