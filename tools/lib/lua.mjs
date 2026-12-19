// Lua 5.1 parsing and name resolution shared by the linter and the API list builder.
import { createRequire } from 'node:module';
const luaparse = createRequire(import.meta.url)('../vendor/luaparse/luaparse.js');

// `text` must be a latin1 string, so every source byte stays one character.
export function parseLua(text) {
  return luaparse.parse(text, {
    luaVersion: '5.1', comments: true, locations: true, encodingMode: 'pseudo-latin1',
  });
}

// Walks the tree, resolves locals, and calls the visitor hooks:
//   node(node, parent, fn)  read(identifier, fn)  write(identifier, fn)
//   unused(variable)        fnEnd(fn)
export function analyze(chunk, v) {
  let scope = null;
  const newFn = (node, parent) => ({ node, parent, constants: new Set(), active: 0, maxLocals: 0, upvalues: new Set() });
  let fn = newFn(chunk, null);

  const push = () => { scope = { parent: scope, vars: new Map(), all: [], fn }; };
  const pop = () => {
    for (const x of scope.all) if (!x.used && v.unused) v.unused(x);
    fn.active -= scope.all.length;
    scope = scope.parent;
  };
  const declare = (id, kind) => {
    const x = { name: id.name, loc: id.loc, kind, used: false, fn };
    scope.vars.set(id.name, x);
    scope.all.push(x);
    fn.active++;
    fn.maxLocals = Math.max(fn.maxLocals, fn.active);
  };
  const find = (name) => {
    for (let s = scope; s; s = s.parent) if (s.vars.has(name)) return s.vars.get(name);
    return null;
  };
  const useUpvalue = (x) => { for (let f = fn; f && f !== x.fn; f = f.parent) f.upvalues.add(x); };
  const ident = (id, isWrite) => {
    const x = find(id.name);
    if (x) {
      if (!isWrite) x.used = true;
      if (x.fn !== fn) useUpvalue(x);
      return;
    }
    fn.constants.add('s:' + id.name);
    (isWrite ? v.write : v.read)?.(id, fn);
  };
  const block = (body) => { push(); body.forEach((s) => visit(s, null)); pop(); };
  const func = (node) => {
    fn = newFn(node, fn);
    push();
    if (node.identifier?.type === 'MemberExpression' && node.identifier.indexer === ':') {
      declare({ name: 'self', loc: node.loc }, 'self');
    }
    node.parameters.forEach((p) => { if (p.type === 'Identifier') declare(p, 'param'); });
    node.body.forEach((s) => visit(s, node));
    pop();
    v.fnEnd?.(fn);
    fn = fn.parent;
  };

  function target(node, parent) {
    if (node.type === 'Identifier') ident(node, true); else visit(node, parent);
  }
  function visit(node, parent) {
    if (!node) return;
    v.node?.(node, parent, fn);
    switch (node.type) {
      case 'Identifier': ident(node, false); break;
      case 'StringLiteral': fn.constants.add('s:' + node.value); break;
      case 'NumericLiteral': fn.constants.add('n:' + node.value); break;
      case 'LocalStatement':
        node.init.forEach((e) => visit(e, node));
        node.variables.forEach((x) => declare(x, 'local'));
        break;
      case 'AssignmentStatement':
        node.init.forEach((e) => visit(e, node));
        node.variables.forEach((x) => target(x, node));
        break;
      case 'FunctionDeclaration':
        if (node.identifier) {
          if (node.isLocal) declare(node.identifier, 'function'); else target(node.identifier, node);
        }
        func(node);
        break;
      case 'ForNumericStatement':
        [node.start, node.end, node.step].forEach((e) => visit(e, node));
        push(); declare(node.variable, 'loop'); node.body.forEach((s) => visit(s, node)); pop();
        break;
      case 'ForGenericStatement':
        node.iterators.forEach((e) => visit(e, node));
        push(); node.variables.forEach((x) => declare(x, 'loop')); node.body.forEach((s) => visit(s, node)); pop();
        break;
      case 'RepeatStatement':
        push(); node.body.forEach((s) => visit(s, node)); visit(node.condition, node); pop();
        break;
      case 'WhileStatement': visit(node.condition, node); block(node.body); break;
      case 'DoStatement': block(node.body); break;
      case 'IfStatement': node.clauses.forEach((c) => { visit(c.condition, c); block(c.body); }); break;
      case 'ReturnStatement': node.arguments.forEach((e) => visit(e, node)); break;
      case 'CallStatement': visit(node.expression, node); break;
      case 'CallExpression': visit(node.base, node); node.arguments.forEach((e) => visit(e, node)); break;
      case 'TableCallExpression': visit(node.base, node); visit(node.arguments, node); break;
      case 'StringCallExpression': visit(node.base, node); visit(node.argument, node); break;
      case 'MemberExpression': fn.constants.add('s:' + node.identifier.name); visit(node.base, node); break;
      case 'IndexExpression': visit(node.base, node); visit(node.index, node); break;
      case 'BinaryExpression':
      case 'LogicalExpression': visit(node.left, node); visit(node.right, node); break;
      case 'UnaryExpression': visit(node.argument, node); break;
      case 'TableConstructorExpression':
        node.fields.forEach((f) => {
          v.node?.(f, node, fn);
          if (f.type === 'TableKeyString') fn.constants.add('s:' + f.key.name);
          if (f.type === 'TableKey') visit(f.key, f);
          visit(f.value, f);
        });
        break;
      default: break; // BreakStatement, literals, varargs
    }
  }

  push();
  chunk.body.forEach((s) => visit(s, chunk));
  pop();
  v.fnEnd?.(fn);
}

// First arguments of a call, for the three call syntaxes.
export function callArgs(node) {
  if (node.type === 'CallExpression') return node.arguments;
  if (node.type === 'StringCallExpression') return [node.argument];
  if (node.type === 'TableCallExpression') return [node.arguments];
  return [];
}
