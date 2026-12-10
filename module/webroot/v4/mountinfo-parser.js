/* Read-only parser for Linux /proc/self/mountinfo snapshots. */
(function (root, factory) {
  const api = factory();
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) root.OmniFontMountInfoParser = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function () {
  'use strict';
  const VERSION = '0.1.0';
  const MAX_BYTES = 2 * 1024 * 1024;
  const MAX_LINES = 20000;
  const TARGETS = [
    '/system', '/system/fonts', '/system_ext', '/system_ext/fonts',
    '/product', '/product/fonts', '/vendor', '/vendor/fonts',
    '/odm', '/odm/fonts', '/data/system/theme', '/data/system/theme/fonts'
  ];
  function fail(code, message) { const error = new Error(message); error.code = code; throw error; }
  function unescapeField(value) {
    return value.replace(/\\([0-7]{3})/g, function (_, octal) {
      const code = parseInt(octal, 8);
      if (code > 255) fail('MOUNTINFO_ESCAPE_RANGE', 'Mountinfo escape is outside one byte');
      return String.fromCharCode(code);
    });
  }
  function relation(mountpoint, target) {
    if (mountpoint === target) return 'exact';
    if (target.startsWith(mountpoint === '/' ? '/' : mountpoint + '/')) return 'ancestor';
    if (mountpoint.startsWith(target + '/')) return 'descendant';
    return null;
  }
  function classify(entry) {
    if (entry.fsType === 'overlay') return 'overlay-filesystem';
    if (entry.root !== '/') return 'bind-or-subtree-candidate';
    return 'filesystem-or-provider-unknown';
  }
  function observeTargets(mounts) {
    return TARGETS.map(function (target) {
      const candidates = mounts.filter(function (entry) {
        return entry.mountpoint === target ||
          target.startsWith(entry.mountpoint === '/' ? '/' : entry.mountpoint + '/');
      });
      if (!candidates.length) return {
        target, status: 'no-visible-covering-mount', candidateMountIds: [],
        providerIdentity: 'unknown', mountSuccess: 'not-established'
      };
      const longest = Math.max.apply(null, candidates.map(x => x.mountpoint.length));
      const nearest = candidates.filter(x => x.mountpoint.length === longest);
      return {
        target,
        status: nearest[0].mountpoint === target ? 'exact-mountpoint-observed' : 'covered-by-ancestor-mount',
        coveringMountpoint: nearest[0].mountpoint,
        candidateMountIds: nearest.map(x => x.mountId),
        candidateCount: nearest.length,
        stackedOrAmbiguous: nearest.length > 1,
        selection: nearest.length > 1 ? 'ambiguous-stacked-mounts' : 'candidate-only',
        providerIdentity: 'unknown',
        mountSuccess: 'not-established'
      };
    });
  }
  function parse(text, options) {
    options = options || {};
    if (typeof text !== 'string') fail('MOUNTINFO_INPUT', 'Mountinfo input must be a string');
    const maxBytes = Number.isInteger(options.maxBytes) ? Math.min(Math.max(options.maxBytes, 1), MAX_BYTES) : MAX_BYTES;
    const maxLines = Number.isInteger(options.maxLines) ? Math.min(Math.max(options.maxLines, 1), MAX_LINES) : MAX_LINES;
    if (BufferlessByteLength(text) > maxBytes) fail('MOUNTINFO_TOO_LARGE', 'Mountinfo snapshot exceeds the size limit');
    const lines = text.split('\n');
    if (lines.length > maxLines + 1) fail('MOUNTINFO_TOO_MANY_LINES', 'Mountinfo snapshot exceeds the line limit');
    const mounts = [];
    const errors = [];
    for (let index = 0; index < lines.length; index++) {
      const line = lines[index].trim();
      if (!line) continue;
      if (line === 'OMNIFONT_MOUNTINFO_CAPTURE_TRUNCATED') {
        errors.push({ line: index + 1, code: 'CAPTURE_TRUNCATED' });
        continue;
      }
      const fields = line.split(' ');
      const separator = fields.indexOf('-');
      if (separator < 6 || separator + 3 >= fields.length) {
        errors.push({ line: index + 1, code: 'MALFORMED_RECORD' });
        continue;
      }
      const mountId = fields[0], parentId = fields[1], device = fields[2];
      if (!/^\d+$/.test(mountId) || !/^\d+$/.test(parentId) || !/^\d+:\d+$/.test(device)) {
        errors.push({ line: index + 1, code: 'INVALID_IDENTITY_FIELDS' });
        continue;
      }
      try {
        const entry = {
          mountId: Number(mountId), parentId: Number(parentId), device,
          root: unescapeField(fields[3]), mountpoint: unescapeField(fields[4]),
          mountOptions: fields[5], optionalFields: fields.slice(6, separator).map(unescapeField),
          fsType: unescapeField(fields[separator + 1]),
          source: unescapeField(fields[separator + 2]),
          superOptions: fields.slice(separator + 3).join(' ')
        };
        if (!entry.mountpoint.startsWith('/')) {
          errors.push({ line: index + 1, code: 'NON_ABSOLUTE_MOUNTPOINT' });
          continue;
        }
        const matches = TARGETS.map(target => ({ target, relation: relation(entry.mountpoint, target) })).filter(x => x.relation);
        if (!matches.length) continue;
        entry.targets = matches;
        entry.filesystemClass = classify(entry);
        entry.providerIdentity = 'unknown';
        mounts.push(entry);
      } catch (error) {
        errors.push({ line: index + 1, code: error.code || 'INVALID_ESCAPE' });
      }
    }
    return {
      schema: 'omnifont.mountinfo-observation.v1',
      readOnly: true,
      source: '/proc/self/mountinfo',
      namespaceScope: 'current-process-mount-namespace',
      snapshotScope: 'filtered-target-relevant-mountpoints',
      complete: errors.length === 0,
      limits: { maxBytes, maxLines },
      targetPaths: TARGETS.slice(),
      mountCount: mounts.length,
      mounts,
      mountNamespace: typeof options.namespaceId === 'string' ? options.namespaceId.slice(0, 128) : 'unknown',
      targetObservations: observeTargets(mounts),
      malformedRecordCount: errors.length,
      errors,
      interpretation: {
        overlayObserved: mounts.some(x => x.fsType === 'overlay'),
        providerIdentity: 'unknown',
        mountSuccess: 'not-established',
        note: 'Mountinfo describes this process namespace only and this snapshot is filtered to target-relevant mountpoints. Overlay filesystem type or a non-root mount root is not proof of OmniFont/provider ownership or Android font selection.'
      }
    };
  }
  function BufferlessByteLength(value) {
    if (typeof Buffer !== 'undefined' && Buffer.byteLength) return Buffer.byteLength(value, 'utf8');
    return unescape(encodeURIComponent(value)).length;
  }
  return { parse, version: VERSION, targets: TARGETS.slice() };
});
