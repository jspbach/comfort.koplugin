-- Which edition this is. tools/build.sh writes this file for each build; as it stands here, the source tree runs as the
-- Typographer edition, which has everything. Other files read it as `Kit.edition`.
return {
    id = "typographer", -- or "comfort"
    version = "development", -- what the menu shows
    strays = {}, -- in the Comfort edition: the Typographer's files, to sweep up if one was unpacked over the other
}
