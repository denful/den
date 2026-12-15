/**
 * Expressive Code plugin: no copy button on blocks that only show output.
 *
 * File trees, warnings and expected results are for reading, not pasting, so a
 * copy button there is clutter. A `text` block never gets one, and any other
 * block can opt out with `nocopy` in its fence meta (```json nocopy).
 *
 * The frames plugin adds the button while rendering the block, and this hook
 * runs after it, so removing the element here is enough.
 */

const hasClass = (node, name) => {
  const cls = node.properties?.className;
  return Array.isArray(cls) ? cls.includes(name) : cls === name;
};

const dropCopy = (node) => {
  if (!node.children) return;
  node.children = node.children.filter((child) => !(child.type === 'element' && hasClass(child, 'copy')));
  node.children.forEach(dropCopy);
};

export function noCopyOnOutput() {
  return {
    name: 'no-copy-on-output',
    hooks: {
      postprocessRenderedBlock: ({ codeBlock, renderData }) => {
        if (codeBlock.language === 'text' || codeBlock.metaOptions.getBoolean('nocopy')) {
          dropCopy(renderData.blockAst);
        }
      },
    },
  };
}
