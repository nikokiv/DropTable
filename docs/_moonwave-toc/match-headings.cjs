module.exports = function matchHeadings(source) {
  // Moonwave 1.4.2 builds the TOC before sorting members and moving types inline.
  // Use the same member lists as ClassSection for both the mobile and desktop TOCs.
  const marker = "  const windowSize = useWindowSize()"
  if (source.split(marker).length !== 2) {
    throw new Error("Moonwave's API renderer changed. Review the DropTable TOC override.")
  }

  return source.replace(marker, `  const linksById = new Map(tocData.map((link) => [link.id, link]))
  tocData = []
  for (const { name } of SECTIONS) {
    const members = luaClass[name].filter((member) => !skipMembers.has(member))
    if (members.length === 0) continue

    tocData.push(linksById.get(name))
    for (const member of members) {
      tocData.push(linksById.get(member.name))
      for (const type of extraTypes.get(member) || []) {
        const link = linksById.get(type.name)
        if (link) tocData.push({ ...link, level: 4 })
      }
    }
  }
  tocData = tocData.filter(Boolean)

${marker}`)
}
