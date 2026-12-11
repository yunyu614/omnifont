/* Convert an exported profile bundle into a read-only ROM font analysis. */
(function (root, factory) {
  const api = factory(typeof require === 'function' ? require('./rom-font-profile-aggregate.js') : root.OmniFontRomProfileAggregator, typeof require === 'function' ? require('./rom-profile-rules.js') : root.OmniFontRomProfileRules, typeof require === 'function' ? require('./mountinfo-parser.js') : root.OmniFontMountInfoParser, typeof require === 'function' ? require('./runtime-font-evidence.js') : root.OmniFontRuntimeFontEvidence, typeof require === 'function' ? require('./runtime-family-resolution.js') : root.OmniFontRuntimeFamilyResolution);
  if (typeof module === 'object' && module.exports) module.exports = api;
  if (root) root.OmniFontRomProfileBundle = api;
})(typeof globalThis !== 'undefined' ? globalThis : this, function (aggregator, romRules, mountInfoParser, runtimeFontEvidence, runtimeFamilyResolution) {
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
    const runtimeFamilyAssessment = runtimeFamilyResolution
      ? runtimeFamilyResolution.analyze(analysis.reports, runtimeFontObservation)
      : { schema: 'omnifont.runtime-family-resolution.v1', readOnly: true, status: 'analyzer-unavailable', families: [], processTypefaceSelection: 'not-established', glyphRendering: 'not-established' };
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
    // Correlate static configuration references with FontManagerService's
    // current configuration. Matching is by basename only and remains evidence,
    // never a claim that an app selected or rendered the Typeface.
    const runtimeEntries = runtimeFontObservation.fontEntries || [];
    const fontLoadingAssessment = analysis.fontReferenceAudit.map(reference => {
      const candidatePaths = new Set(reference.candidatePaths || []);
      const basename = reference.file;
      const runtimeMatches = runtimeEntries.filter(entry => {
        const paths = [entry.path, entry.originalFile].filter(Boolean);
        return paths.some(path => path.slice(path.lastIndexOf('/') + 1) === basename);
      }).map(entry => ({
        path: entry.path,
        originalFile: entry.originalFile,
        updated: entry.updated === true,
        family: entry.family,
        inventoryStatus: entry.inventoryEvidence ? entry.inventoryEvidence.status : 'not-assessed',
        mountStatus: entry.mountEvidence && entry.mountEvidence.path ? entry.mountEvidence.path.status : 'not-assessed'
      }));
      const presentCandidates = (reference.candidates || []).filter(candidate =>
        candidate.exists === true || candidate.status === 'symlink-target-present');
      const danglingCandidates = (reference.candidates || []).filter(candidate => candidate.status === 'dangling-symlink');
      let fileStatus = 'not-in-inventory';
      if (danglingCandidates.length) fileStatus = 'dangling-symlink';
      else if (presentCandidates.length > 1) fileStatus = 'multiple-present-candidates';
      else if (presentCandidates.length === 1) fileStatus = 'present-in-inventory';
      else if (reference.status === 'missing') fileStatus = 'missing';
      else if (reference.status === 'existence-unverified') fileStatus = 'existence-unverified';
      const mountStatuses = (reference.candidates || []).flatMap(candidate => {
        const evidence = candidate.mountEvidence;
        if (!evidence) return [];
        return [evidence.inventoryPath && evidence.inventoryPath.status,
          evidence.resolvedTarget && evidence.resolvedTarget.status].filter(Boolean);
      });
      let mountStatus = 'evidence-unavailable';
      if (mountStatuses.includes('ambiguous-stacked-mounts')) mountStatus = 'ambiguous';
      else if (mountStatuses.includes('candidate-only')) mountStatus = 'candidate-mount-visible';
      else if (mountStatuses.includes('no-visible-covering-mount')) mountStatus = 'no-visible-covering-mount';
      const runtimeStatus = runtimeMatches.length
        ? 'runtime-basename-observed'
        : runtimeFontObservation.status === 'unavailable' || runtimeFontObservation.status === 'analyzer-unavailable'
          ? 'runtime-evidence-unavailable'
          : runtimeFontObservation.truncated === true || runtimeFontObservation.status === 'service-config-observed-truncated'
            ? 'runtime-not-found-in-truncated-dump'
            : 'not-observed-in-runtime-config';
      return {
        file: basename,
        configReferenceCount: reference.referenceCount,
        configSources: reference.sources,
        configStatus: 'referenced-by-parsed-config',
        inventoryStatus: fileStatus,
        candidatePaths: Array.from(candidatePaths),
        mountStatus,
        runtimeStatus,
        runtimeMatches,
        processTypefaceSelection: 'not-established'
      };
    });
    const assessmentCounts = fontLoadingAssessment.reduce((counts, item) => {
      [item.inventoryStatus, item.mountStatus, item.runtimeStatus].forEach(status => {
        counts[status] = (counts[status] || 0) + 1;
      });
      return counts;
    }, Object.create(null));
    const fontLoadingSummary = {
      schema: 'omnifont.font-loading-assessment.v1',
      readOnly: true,
      referencedFontCount: fontLoadingAssessment.length,
      runtimeConfigStatus: runtimeFontObservation.status,
      stages: {
        configurationParsing: analysis.fontReferenceAudit.length ? 'parsed-references-observed' : 'no-font-references-observed',
        inventory: profile.font_inventory.length ? 'inventory-observed' : 'inventory-unavailable-or-empty',
        mountVisibility: mountObservation ? 'mountinfo-observed-in-collector-namespace' : 'mountinfo-unavailable',
        runtimeFontManager: runtimeFontObservation.status,
        appTypefaceSelection: 'not-established',
        glyphRendering: 'not-established'
      },
      counts: assessmentCounts,
      interpretation: 'A runtime path match shows only that the service dump lists a matching basename; it does not establish app Typeface selection or rendered glyph output.'
    };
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
      runtimeFamilyAssessment,
      fontLoadingSummary,
      fontLoadingAssessment,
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
