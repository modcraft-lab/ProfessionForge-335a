// Project rules as data. ARCHITECTURE.md explains them; tools/check.mjs enforces them.
export const ADDON = 'ProfessionForge';
export const NS = 'PF'; // every file starts with: local _, PF = ...

// Load order of the layers and what each layer may reference through PF.<Layer>.
export const LAYERS = {
  Core: ['Core'],
  Locales: ['Core', 'Locales'],
  Data: ['Data'],
  Engine: ['Data', 'Engine'],
  Game: ['Core', 'Data', 'Engine', 'Game'],
  UI: ['Core', 'Locales', 'Data', 'Engine', 'Game', 'UI'],
};
export const LAYER_ORDER = Object.keys(LAYERS);
export const LAYER_ALIASES = { L: 'Locales' }; // PF.L is the active string table

// Data and Engine run outside the game in tests, so they see only the Lua 5.1 standard library.
export const PURE_LAYERS = ['Data', 'Engine'];
export const LUA_STD = ['_G', 'assert', 'error', 'getmetatable', 'ipairs', 'math', 'next', 'pairs', 'pcall', 'rawequal',
  'rawget', 'rawset', 'select', 'setmetatable', 'string', 'table', 'tonumber', 'tostring', 'type', 'unpack', 'xpcall'];
export const STRING_METHODS = ['byte', 'find', 'format', 'gmatch', 'gsub', 'len', 'lower', 'match', 'rep', 'reverse', 'sub', 'upper'];
// In WoW but not a plain function read by FrameXML.
export const WOW_STD = [...LUA_STD, 'coroutine', 'collectgarbage', 'loadstring', 'print', 'bit', 'date', 'time', 'SlashCmdList'];

export const SAVED_VARIABLES = ['ProfessionForgeDB', 'ProfessionForgeCharDB'];
export const ALLOWED_GLOBAL_WRITES = [/^SLASH_PROFESSIONFORGE\d+$/, /^BINDING_(HEADER|NAME)_PROFESSIONFORGE/];

// Calls that may appear only in the listed place.
export const CONFINED = [
  { rule: 'craft-api', where: /^Game\//, name: /TradeSkill|Tradeskill|^CastSpell|^GetItemCount$|^GetContainer|^UseItem|^UseContainer/,
    why: 'the trade skill, bag and cast API is called only in Game/' },
  { rule: 'saved-variables', where: /^Core\/Database\.lua$/, name: new RegExp(`^(${SAVED_VARIABLES.join('|')})$`),
    why: 'SavedVariables are read and written only in Core/Database.lua' },
];
export const CONFINED_METHODS = [
  { rule: 'server-query', where: /^Core\/ItemQuery\.lua$/, name: 'SetHyperlink', why: 'an uncached item link makes Warmane disconnect the client; use PF.Core.ItemQuery' },
];
export const ONUPDATE_FILES = /^Core\/Timer\.lua$/;

// Methods and functions from later clients. All are absent from the 12340 WoW.exe.
export const MODERN = {
  SetShown: 'Show()/Hide()', SetEnabled: 'Enable()/Disable()', SetColorTexture: 'SetTexture(r, g, b, a)', SetAtlas: 'SetTexture + SetTexCoord',
  RegisterUnitEvent: 'RegisterEvent + a unit check', SetItemByID: 'PF.Core.ItemQuery', SetMask: 'a pre-cut texture',
  CreateMaskTexture: 'a pre-cut texture', SetClipsChildren: 'a ScrollFrame', SetResizeBounds: 'SetMinResize/SetMaxResize',
};

export const LIMITS = {
  constants: 262144, // per function, Lua 5.1 MAXARG_Bx
  locals: 200,
  upvalues: 60,
  fileLines: 600, // hand-written files; Data/ and Locales/ are generated
};

export const REQUIRED_DOCS = ['AGENTS.md', 'CLAUDE.md', 'GEMINI.md', 'README.md', 'ARCHITECTURE.md', 'CHANGELOG.md', 'docs/SECURITY.md', 'docs/STATUS.md', 'docs/ROADMAP.md',
  'docs/FEATURES.md', 'docs/IDEAS.md', 'docs/DATA.md', 'docs/UI.md', 'docs/DECISIONS.md', 'docs/sessions/TEMPLATE.md'];
export const SESSION_SECTIONS = ['Мета', 'Зроблено', 'Перевірено', 'Відкриті питання', 'Наступний крок'];
