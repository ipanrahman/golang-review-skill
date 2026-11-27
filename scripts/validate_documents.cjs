const fs = require('node:fs')
const path = require('node:path')
const MarkdownIt = require('markdown-it')
const yaml = require('js-yaml')

const [root, ...frontmatterFiles] = process.argv.slice(2)
const files = fs.readFileSync(0, 'utf8').split('\0').filter(Boolean)
const markdown = new MarkdownIt()
const documents = new Map()
let failed = false

function fail(file, message) {
  console.error(`${file}: ${message}`)
  failed = true
}

function parse(file) {
  if (documents.has(file)) return documents.get(file)

  const content = fs.readFileSync(path.join(root, file), 'utf8')
  const frontmatter = /^---\r?\n([\s\S]*?)\r?\n---(?:\r?\n|$)/.exec(content)
  const tokens = markdown.parse(frontmatter ? content.slice(frontmatter[0].length) : content, {})
  const anchors = new Set()
  const counts = new Map()
  for (const [index, token] of tokens.entries()) {
    if (token.type !== 'heading_open') continue
    const text = tokens[index + 1].children
      .filter(child => ['text', 'code_inline', 'image'].includes(child.type))
      .map(child => child.content)
      .join('')
    const slug = text.toLowerCase().replace(/[^\p{L}\p{N}\p{M}\p{S} _-]/gu, '').replace(/ /g, '-')
    let suffix = counts.get(slug) || 0
    let anchor = suffix ? `${slug}-${suffix}` : slug
    while (anchors.has(anchor)) {
      suffix += 1
      anchor = `${slug}-${suffix}`
    }
    counts.set(slug, suffix + 1)
    anchors.add(anchor)
  }
  const result = { frontmatter, tokens, anchors }
  documents.set(file, result)
  return result
}

const scopes = {
  'references/security.md': 'implementation',
  'references/owasp-security.md': 'mapping',
  'references/api-security.md': 'api',
  'references/ai-agent-security.md': 'ai-agent',
}

function nonempty(value) {
  return typeof value === 'string' && value.trim().length > 0
}

for (const file of frontmatterFiles) {
  if (!fs.existsSync(path.join(root, file))) continue
  const { frontmatter } = parse(file)
  if (!frontmatter) {
    fail(file, `Frontmatter delimiters invalid: ${file}`)
    continue
  }
  let data
  try {
    data = yaml.load(frontmatter[1])
  } catch (error) {
    fail(file, `Invalid YAML frontmatter: ${error.reason || error.message}`)
    continue
  }
  if (!data || typeof data !== 'object' || Array.isArray(data)) {
    fail(file, 'Frontmatter must be a YAML mapping')
    continue
  }
  if (file === 'SKILL.md') {
    if (data.name !== 'golang-review') fail(file, 'Name must be golang-review')
    if (!nonempty(data.description) || !data.description.startsWith('Use when') || data.description.length > 1024) {
      fail(file, "Description must start with 'Use when' and be at most 1024 characters")
    }
    const metadata = data.metadata
    if (!metadata || Array.isArray(metadata) || typeof metadata !== 'object' ||
        !nonempty(metadata.category) || !nonempty(metadata.triggers) ||
        Object.values(metadata).some(value => typeof value !== 'string')) {
      fail(file, 'Skill metadata must map keys to strings and include category and triggers')
    }
  } else {
    if (!nonempty(data.description)) fail(file, 'Description is required')
    if (file.endsWith('.mdc')) {
      if (typeof data.alwaysApply !== 'boolean' || !Array.isArray(data.globs) ||
          !data.globs.length || !data.globs.every(nonempty)) {
        fail(file, 'Cursor globs and alwaysApply must declare the activation scope')
      }
    } else {
      const tags = data.metadata?.tags
      if (!Array.isArray(tags) || !tags.length || !tags.every(nonempty)) {
        fail(file, 'metadata.tags must be a nonempty list of strings')
      }
    }
    const scope = scopes[file]
    if (scope && data.scope !== scope) fail(file, `Reference must declare scope '${scope}'`)
  }
}

function checkRouting() {
  const { tokens } = parse('SKILL.md')
  let routing = false
  let row
  const rows = []
  for (const [index, token] of tokens.entries()) {
    if (token.type === 'heading_open') {
      routing = token.tag === 'h2' && tokens[index + 1].content === 'Reference Routing'
    }
    if (!routing) continue
    if (token.type === 'tr_open') row = []
    if (row && token.type === 'inline') row.push(token)
    if (token.type === 'tr_close') {
      rows.push(row)
      row = undefined
    }
  }
  for (const file of frontmatterFiles.filter(name => name.startsWith('references/'))) {
    const matches = rows.filter(cells => cells[2]?.children.some(token =>
      token.type === 'link_open' && token.attrGet('href') === file))
    if (matches.length !== 1) {
      fail('SKILL.md', `Must contain exactly one routing link for ${file} (found ${matches.length})`)
    } else if (!matches[0][3] || ['', '—', '-'].includes(matches[0][3].content.trim())) {
      fail('SKILL.md', `Routing rule for ${file} has no activation condition`)
    }
  }
}

if (fs.existsSync(path.join(root, 'SKILL.md'))) checkRouting()

for (const file of files) {
  if (!fs.existsSync(path.join(root, file))) continue
  const { tokens } = parse(file)
  for (const token of tokens) {
    for (const child of token.children || []) {
      const url = child.type === 'link_open' ? child.attrGet('href')
        : child.type === 'image' ? child.attrGet('src') : null
      if (!url || /^(?:[a-z][a-z\d+.-]*:|\/\/)/i.test(url)) continue

      const [target, fragment] = url.split('#')
      const relative = target.split('?')[0]
      const resolved = relative
        ? path.relative(root, relative.startsWith('/')
          ? path.join(root, decodeURI(relative))
          : path.resolve(root, path.dirname(file), decodeURI(relative)))
        : file
      if (resolved === '..' || resolved.startsWith(`..${path.sep}`) ||
          !fs.existsSync(path.join(root, resolved))) {
        fail(file, `Broken Markdown link: ${url}`)
      } else if (fragment && /\.(md|mdc)$/.test(resolved) &&
                 !parse(resolved).anchors.has(decodeURIComponent(fragment))) {
        fail(file, `Broken Markdown link fragment: ${url}`)
      }
    }
  }
}

process.exitCode = failed ? 1 : 0
