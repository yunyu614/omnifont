/* Convert an exported profile bundle into a read-only ROM font analysis. */
(function (root, factory) {
  const api = factory(typeof require === 'function' ? require('./rom-font-profile-aggregate.js') : root.OmniFontRomProfileAggregator, typeof require === 'function' ? require('./rom-profile-rules.js') : root.OmniFontRomProfileRules, typeof require === 'function' ? require('./mountinfo-parser.js') : root.OmniFontMountInfoParser, typeof require === 'function' ? require('./runtime-font-evidence.js') : root.OmniFontRuntimeFontEvidence);
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) root.OmniFontRomProfileBundle = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function (aggregator, romRules, mountInfoParser, runtimeFontEvidence) {
  'use strict';
  function fail(code, message) { const e = new Error(message); e.code = code; throw e; }
  function analyzeBundle(bundle, options) {
    if (!bundle || bundle.schema !== 'omnifont.profile-bundle.v1' || bundle.read_only !== true) {
      fail('PROFILE_BUNDLE_SCHEMA', 'Expected a read-only omnifont.profile-bundle.v1 object');
    }
    const profile = bundle.profile;
    const dump = bundle.configuration_dump;
    if (!profile || profile.schema !== 'omnifont.profile-report.v1' ||
        !dump || dump.schema !== 'omnifont.profile-dump.v1') {
      fail('PROFILE_BUNDLE_COMPONENT', 'Profile report or configuration dump is missing or has an unsupported schema');
    }
    if (!Array.isArray(dump.sources) || !Array.isArray(profile.font_inventory)) {
      fail('PROFILE_BUNDLE_SHAPE', 'Bundle sources and font inventory must be arrays');
    }
    const included = dump.sources.filter(x => x && x.status === 'included' &&
      typeof x.path === 'string' && typeof x.xml === 'string');
    if (!included.length) fail('PROFILE_BUNDLE_NO_XML', 'No configuration XML source was included in this bundle');
    const sources = included.map(x => ({
      path: x.path, sha256: typeof x.sha256 === 'string' ? x.sha256 : null,
      xml: x.xml
    }));
    const analysis = aggregator.aggregate(sources, profile.font_inventory, options);
    const romFingerprint = romRules.evaluate({ profile, configuration_dump: dump, _parsedSources: analysis.reports }, options && options.romProfileRules ? options.romProfileRules : { schema: romRules.schema, rules: [] });
    const runtimeFontConfig = dump.runtime_font_config || null;
    const runtimeFontObservation = runtimeFontEvidence
      ? runtimeFontEvidence.analyze(runtimeFontConfig)
      : { schema: 'omnifont.runtime-font-evidence.v1', status: 'analyzer-unavailable', fontEntries: [], fontEntryCount: 0, processTypefaceSelection: 'not-established' };
    const inventoryByPath = new Map(profile.font_inventory.map(item => [item && item.path, item]));
    runtimeFontObservation.fontEntries.forEach(entry => {
      const item = inventoryByPath.get(entry.path);
      entry.inventoryEvidence = item ? {
        status: item.exists === true ? 'path-present-in-inventory' : item.exists === false ? 'path-missing-in-inventory' : 'existence-unverified',
        isSymlink: item.is_symlink === true,
        resolvedPath: typeof item.resolved_path === 'string' ? item.resolved_path : null
      } : { status: 'not-in-inventory' };
    });
    let mountObservation = null;
    if (mountInfoParser && profile.mountinfo_status === 'filtered-target-relevant' && typeof profile.mountinfo === 'string' && profile.mountinfo.length) {
      try {
        mountObservation = mountInfoParser.parse(profile.mountinfo, Object.assign({}, options && options.mountInfoLimits, { namespaceId: profile.mount_namespace || 'unknown' }));
      } catch (error) {
        mountObservation = {
          schema: 'omnifont.mountinfo-observation.v1', readOnly: true,
          status: 'rejected', errorCode: error && error.code ? error.code : 'MOUNTINFO_PARSE_FAILED',
          providerIdentity: 'unknown', mountSuccess: 'not-established'
        };
      }
    }
    if (mountObservation && Array.isArray(mountObservation.mounts)) {
      function mountCandidates(path) {
        if (typeof path !== 'string' || !path.startsWith('/')) return { status: 'unavailable', candidates: [] };
        const matches = mountObservation.mounts.filter(entry =>
          path === entry.mountpoint || path.startsWith(entry.mountpoint === '/' ? '/' : entry.mountpoint + '/'));
        if (!matches.length) return { status: 'no-visible-covering-mount', candidates: [] };
        const depth = Math.max.apply(null, matches.map(entry => entry.mountpoint.length));
        const nearest = matches.filter(entry => entry.mountpoint.length === depth);
        return {
          status: nearest.length > 1 ? 'ambiguous-stacked-mounts' : 'candidate-only',
          coveringMountpoint: nearest[0].mountpoint,
          candidates: nearest.map(entry => ({
            mountId: entry.mountId, parentId: entry.parentId, device: entry.device,
            root: entry.root, mountpoint: entry.mountpoint, fsType: entry.fsType,
            source: entry.source, filesystemClass: entry.filesystemClass
          }))
        };
      }
      runtimeFontObservation.fontEntries.forEach(entry => {
        entry.mountEvidence = {
          path: mountCandidates(entry.path),
          providerIdentity: 'unknown',
          fontSelection: 'not-established',
          mountNamespace: mountObservation.mountNamespace
        };
      });
      analysis.fontReferenceAudit.forEach(reference => {
        reference.candidates.forEach(candidate => {
          candidate.mountEvidence = {
            inventoryPath: mountCandidates(candidate.path),
            resolvedTarget: candidate.resolvedPath ? mountCandidates(candidate.resolvedPath) : { status: 'not-a-resolved-symlink', candidates: [] },
            providerIdentity: 'unknown',
            fontSelection: 'not-established'
          };
        });
      });
      analysis.mountEvidenceSummary = {
        mountNamespace: mountObservation.mountNamespace,
        fontReferences: analysis.fontReferenceAudit.length,
        candidateAssociations: analysis.fontReferenceAudit.reduce((count, reference) =>
          count + reference.candidates.filter(candidate => candidate.mountEvidence.inventoryPath.candidates.length > 0 || candidate.mountEvidence.resolvedTarget.candidates.length > 0).length, 0),
        providerIdentity: 'unknown',
        fontSelection: 'not-established'
      };
    }
    return {
      ok: true,
      format: 'android-font-profile-bundle-analysis',
      readOnly: true,
      device: profile.device || null,
      manager: profile.manager || null,
      rom: profile.rom || null,
      romFingerprint,
      mountObservation,
      runtimeFontObservation,
      sourceStatus: dump.sources.map(x => ({
        path: x && typeof x.path === 'string' ? x.path : null,
        status: x && typeof x.status === 'string' ? x.status : 'invalid-entry',
        sizeBytes: Number.isFinite(x && x.size_bytes) ? x.size_bytes : null
      })),
      analysis
    };
  }
  return { analyzeBundle, version: '0.1.0' };
});
