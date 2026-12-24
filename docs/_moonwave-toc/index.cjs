module.exports = function moonwaveToc() {
  return {
    name: "droptable-moonwave-toc",
    configureWebpack() {
      return {
        module: {
          rules: [
            {
              test: /[\\/]docusaurus-plugin-moonwave[\\/]src[\\/]components[\\/]LuaClass\.js$/,
              use: [require.resolve("./match-headings.cjs")],
            },
          ],
        },
      }
    },
  }
}
