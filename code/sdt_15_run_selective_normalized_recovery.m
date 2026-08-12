function summaryTable = sdt_15_run_selective_normalized_recovery()
%SDT_15_RUN_SELECTIVE_NORMALIZED_RECOVERY
% Re-run Blind / Prior / Temporal recovery using a SELECTIVE
% stable-address photometric normalization gate.
%
% Why selective?
% --------------
% Stage 1K showed that affine stable-address normalization works very well
% for global brightness/gamma/color-drift, but can become degenerate under
% Gaussian noise (very small fitted scale + very large offset). Therefore
% normalization is applied only when calibration diagnostics indicate that
% the estimated transform is both useful and plausible.
%
% The gate uses ONLY normalization diagnostics. It does NOT use:
%   - perturbation family
%   - perturbation severity
%   - GT mask
%
% Gate (locked for this pilot):
%   median residual before >= 5
%   residual ratio after/before <= 0.25
%   every channel scale in [0.55, 2.00]
%   every |offset| <= 100
%
% If the gate fails, the raw perturbed observation is used.
%
% Outputs
% -------
% <scanWorkFolder>/stage1/selective_normalized_recovery_pilot_150/
%   selective_normalized_recovery_summary.csv
%   selective_normalized_recovery_report.txt
%   <caseID>/recovery.mat
%   <caseID>/recovery_report.txt
%
% Next step:
%   evaluate against the same GT and compare with raw sdt_12 results.

clc;
close all;

cfg = sdt_config();

fprintf('\n============================================================\n');
fprintf('STAGE 1L: SELECTIVE NORMALIZED RECOVERY PILOT\n');
fprintf('Stable-address normalization gate + Blind/Prior/Temporal\n');
fprintf('============================================================\n');

%% ============================================================
% 1. DEFINITIONS
% =============================================================

families = { ...
    'brightness', ...
    'gamma', ...
    'color_drift', ...
    'gaussian_noise', ...
    'blur', ...
    'occlusion'};

severityNames = {'mild','moderate','severe'};

nFamilies = numel(families);
nSeverities = numel(severityNames);
nCases = nFamilies * nSeverities;

% Locked pilot gate.
minResidualBefore = 5.0;
maxResidualRatio = 0.25;
minScale = 0.55;
maxScale = 2.00;
maxAbsOffset = 100.0;

stage1Folder = fullfile(cfg.scanWorkFolder, 'stage1');

inputRoot = fullfile( ...
    stage1Folder, ...
    'stable_address_normalization_pilot_150');

assert(isfolder(inputRoot), ...
    'Missing normalization pilot folder: %s', inputRoot);

outputRoot = fullfile( ...
    stage1Folder, ...
    'selective_normalized_recovery_pilot_150');

if ~isfolder(outputRoot)
    mkdir(outputRoot);
end

summaryCsvFile = fullfile( ...
    outputRoot, ...
    'selective_normalized_recovery_summary.csv');

summaryReportFile = fullfile( ...
    outputRoot, ...
    'selective_normalized_recovery_report.txt');

%% ============================================================
% 2. PREALLOCATE SUMMARY
% =============================================================

CaseID = strings(nCases,1);
Family = strings(nCases,1);
Severity = strings(nCases,1);

UseNormalization = false(nCases,1);
ResidualBefore = zeros(nCases,1);
ResidualAfter = zeros(nCases,1);
ResidualRatio = zeros(nCases,1);

MinChannelScale = zeros(nCases,1);
MaxChannelScale = zeros(nCases,1);
MaxAbsChannelOffset = zeros(nCases,1);

GTFaces = zeros(nCases,1);

BlindFaces = zeros(nCases,1);
PriorFaces = zeros(nCases,1);
TemporalFaces = zeros(nCases,1);

BlindArea_cm2 = zeros(nCases,1);
PriorArea_cm2 = zeros(nCases,1);
TemporalArea_cm2 = zeros(nCases,1);

BlindThreshold = zeros(nCases,1);
PriorThreshold = zeros(nCases,1);
TemporalChangeThreshold = zeros(nCases,1);

TemporalAddedFaces = zeros(nCases,1);
TemporalRemovedFaces = zeros(nCases,1);

BlindRuntime_s = zeros(nCases,1);
PriorRuntime_s = zeros(nCases,1);
TemporalRuntime_s = zeros(nCases,1);

%% ============================================================
% 3. LOOP
% =============================================================

caseIndex = 0;

for familyIndex = 1:nFamilies

    family = families{familyIndex};

    for severityIndex = 1:nSeverities

        severity = severityNames{severityIndex};
        caseIndex = caseIndex + 1;

        caseID = sprintf('%s_%s', family, severity);

        fprintf('\n------------------------------------------------------------\n');
        fprintf('%02d/%02d  %s\n', caseIndex, nCases, caseID);
        fprintf('------------------------------------------------------------\n');

        inputMatFile = fullfile( ...
            inputRoot, ...
            caseID, ...
            'normalized_observation.mat');

        assert(isfile(inputMatFile), ...
            'Missing normalized observation MAT: %s', inputMatFile);

        S = load(inputMatFile, 'N');
        N = S.N;

        localFaceIDs = double(N.localFaceIDs(:));
        localArea = double(N.localAreaCm2(:));
        localU = double(N.localUcm(:));
        localV = double(N.localVcm(:));

        baselineMask = logical(N.baselineMask(:));
        followupGTMask = logical(N.followupGTMask(:));

        baselineRGB = double(N.baselineSyntheticRGB);
        rawRGB = double(N.rawPerturbedFollowupRGB);
        normalizedRGB = double(N.normalizedFollowupRGB);

        scales = double(N.channelScale(:));
        offsets = double(N.channelOffset(:));

        before = double(N.medianCalibrationResidualBefore);
        after = double(N.medianCalibrationResidualAfter);

        if before <= eps
            ratio = 1.0;
        else
            ratio = after / before;
        end

        minScaleNow = min(scales);
        maxScaleNow = max(scales);
        maxAbsOffsetNow = max(abs(offsets));

        useNorm = ...
            before >= minResidualBefore && ...
            ratio <= maxResidualRatio && ...
            minScaleNow >= minScale && ...
            maxScaleNow <= maxScale && ...
            maxAbsOffsetNow <= maxAbsOffset;

        if useNorm
            currentRGB = normalizedRGB;
            sourceLabel = 'normalized';
        else
            currentRGB = rawRGB;
            sourceLabel = 'raw';
        end

        fprintf('Input selected       : %s\n', sourceLabel);
        fprintf('Residual median      : %.6f -> %.6f (ratio %.6f)\n', ...
            before, after, ratio);
        fprintf('Scale range          : %.6f .. %.6f\n', ...
            minScaleNow, maxScaleNow);
        fprintf('Max |offset|         : %.6f\n', maxAbsOffsetNow);
        fprintf('GT faces             : %d\n', nnz(followupGTMask));

        %% ----------------------------------------------------
        % Graph
        % -----------------------------------------------------

        DT = delaunayTriangulation(localU, localV);
        E = edges(DT);
        G = graph(E(:,1), E(:,2));

        %% ----------------------------------------------------
        % Common scores
        % -----------------------------------------------------

        baselineRedness = redness_score(baselineRGB);
        currentRedness = redness_score(currentRGB);

        changeField = sqrt(sum((currentRGB - baselineRGB).^2, 2));

        %% ====================================================
        % BLIND
        % =====================================================

        t = tic;

        blindThreshold = otsu_threshold(currentRedness);
        blindCandidate = currentRedness >= blindThreshold;

        [~, blindSeed] = max(currentRedness);

        blindMask = keep_component_with_seed( ...
            G, blindCandidate, blindSeed);

        if nnz(blindMask) < 20

            [~, idxSort] = sort(currentRedness, 'descend');

            highMask = false(numel(currentRedness),1);
            nHigh = max(20, round(0.01 * numel(currentRedness)));

            highMask(idxSort(1:nHigh)) = true;

            blindMask = keep_component_with_seed( ...
                G, highMask, blindSeed);
        end

        blindRuntime = toc(t);

        %% ====================================================
        % PRIOR
        % =====================================================

        t = tic;

        lesionRef = median(baselineRedness(baselineMask));
        backgroundRef = median(baselineRedness(~baselineMask));

        priorThreshold = 0.5 * (lesionRef + backgroundRef);

        priorCandidate = currentRedness >= priorThreshold;

        priorSeedRegion = neighbor_mask(G, baselineMask);

        priorMask = keep_components_touching_seedmask( ...
            G, priorCandidate, priorSeedRegion);

        priorRuntime = toc(t);

        %% ====================================================
        % TEMPORAL
        % =====================================================

        t = tic;

        changeMedian = median(changeField);
        changeMAD = median(abs(changeField - changeMedian));

        temporalChangeThreshold = max( ...
            0.5, ...
            changeMedian + 3 * changeMAD);

        changedCandidate = changeField > temporalChangeThreshold;

        currentLesionLike = currentRedness >= priorThreshold;

        addCandidate = ...
            changedCandidate & ...
            ~baselineMask & ...
            currentLesionLike;

        removeCandidate = ...
            changedCandidate & ...
            baselineMask & ...
            ~currentLesionLike;

        baselineNeighbour = neighbor_mask(G, baselineMask);

        addMask = keep_components_touching_seedmask( ...
            G, addCandidate, baselineNeighbour);

        baselineBoundary = boundary_mask_from_graph( ...
            baselineMask, G);

        removalSeedRegion = neighbor_mask( ...
            G, baselineBoundary);

        removeMask = keep_components_touching_seedmask( ...
            G, removeCandidate, removalSeedRegion);

        temporalMask = ...
            (baselineMask | addMask) & ~removeMask;

        temporalRuntime = toc(t);

        %% ----------------------------------------------------
        % Console
        % -----------------------------------------------------

        fprintf('Predicted faces: Blind %d | Prior %d | Temporal %d\n', ...
            nnz(blindMask), nnz(priorMask), nnz(temporalMask));

        fprintf('Temporal transitions: +%d / -%d faces\n', ...
            nnz(addMask), nnz(removeMask));

        fprintf('Runtime (s): Blind %.4f | Prior %.4f | Temporal %.4f\n', ...
            blindRuntime, priorRuntime, temporalRuntime);

        %% ----------------------------------------------------
        % Save recovery
        % -----------------------------------------------------

        caseOutputFolder = fullfile(outputRoot, caseID);

        if ~isfolder(caseOutputFolder)
            mkdir(caseOutputFolder);
        end

        recoveryMatFile = fullfile( ...
            caseOutputFolder, ...
            'recovery.mat');

        recoveryReportFile = fullfile( ...
            caseOutputFolder, ...
            'recovery_report.txt');

        recovery = struct();

        recovery.caseID = caseID;
        recovery.family = family;
        recovery.severity = severity;

        recovery.caseName = N.caseName;
        recovery.scanBase = N.scanBase;

        recovery.sourceNormalizationMat = inputMatFile;
        recovery.usedNormalization = useNorm;
        recovery.inputSourceLabel = sourceLabel;

        recovery.gate = struct( ...
            'minResidualBefore', minResidualBefore, ...
            'maxResidualRatio', maxResidualRatio, ...
            'minScale', minScale, ...
            'maxScale', maxScale, ...
            'maxAbsOffset', maxAbsOffset);

        recovery.normalizationDiagnostics = struct( ...
            'residualBefore', before, ...
            'residualAfter', after, ...
            'residualRatio', ratio, ...
            'minChannelScale', minScaleNow, ...
            'maxChannelScale', maxScaleNow, ...
            'maxAbsChannelOffset', maxAbsOffsetNow);

        recovery.localFaceIDs = localFaceIDs;
        recovery.localAreaCm2 = localArea;
        recovery.localUcm = localU;
        recovery.localVcm = localV;

        recovery.followupGTMask = followupGTMask;
        recovery.baselineMask = baselineMask;

        recovery.baselineSyntheticRGB = uint8(round(baselineRGB));
        recovery.rawPerturbedFollowupRGB = uint8(round(rawRGB));
        recovery.normalizedFollowupRGB = uint8(round(normalizedRGB));
        recovery.selectedFollowupRGB = uint8(round(currentRGB));

        recovery.blindMask = blindMask;
        recovery.priorMask = priorMask;
        recovery.temporalMask = temporalMask;

        recovery.temporalAddMask = addMask;
        recovery.temporalRemoveMask = removeMask;

        recovery.blindThreshold = blindThreshold;
        recovery.priorThreshold = priorThreshold;
        recovery.temporalChangeThreshold = temporalChangeThreshold;

        recovery.runtimeSeconds = struct( ...
            'blind', blindRuntime, ...
            'prior', priorRuntime, ...
            'temporal', temporalRuntime);

        recovery.createdTime = char(datetime( ...
            'now', ...
            'Format', 'yyyy-MM-dd HH:mm:ss'));

        save(recoveryMatFile, 'recovery', '-v7.3');

        %% ----------------------------------------------------
        % Report
        % -----------------------------------------------------

        fid = fopen(recoveryReportFile, 'wt');

        if fid == -1
            error('Could not write report: %s', recoveryReportFile);
        end

        fprintf(fid, 'SELECTIVE NORMALIZED RECOVERY REPORT\n');
        fprintf(fid, 'Generated: %s\n', recovery.createdTime);
        fprintf(fid, 'Case ID: %s\n', caseID);
        fprintf(fid, 'Family: %s\n', family);
        fprintf(fid, 'Severity: %s\n\n', severity);

        fprintf(fid, 'Used normalization: %d\n', useNorm);
        fprintf(fid, 'Input source: %s\n', sourceLabel);
        fprintf(fid, 'Residual before: %.12f\n', before);
        fprintf(fid, 'Residual after: %.12f\n', after);
        fprintf(fid, 'Residual ratio: %.12f\n', ratio);
        fprintf(fid, 'Min scale: %.12f\n', minScaleNow);
        fprintf(fid, 'Max scale: %.12f\n', maxScaleNow);
        fprintf(fid, 'Max abs offset: %.12f\n\n', maxAbsOffsetNow);

        fprintf(fid, 'Predicted faces:\n');
        fprintf(fid, '  Blind: %d\n', nnz(blindMask));
        fprintf(fid, '  Prior: %d\n', nnz(priorMask));
        fprintf(fid, '  Temporal: %d\n\n', nnz(temporalMask));

        fprintf(fid, 'Temporal transitions: +%d / -%d\n\n', ...
            nnz(addMask), nnz(removeMask));

        fprintf(fid, 'Recovery MAT: %s\n', recoveryMatFile);

        fclose(fid);

        %% ----------------------------------------------------
        % Summary
        % -----------------------------------------------------

        CaseID(caseIndex) = string(caseID);
        Family(caseIndex) = string(family);
        Severity(caseIndex) = string(severity);

        UseNormalization(caseIndex) = useNorm;

        ResidualBefore(caseIndex) = before;
        ResidualAfter(caseIndex) = after;
        ResidualRatio(caseIndex) = ratio;

        MinChannelScale(caseIndex) = minScaleNow;
        MaxChannelScale(caseIndex) = maxScaleNow;
        MaxAbsChannelOffset(caseIndex) = maxAbsOffsetNow;

        GTFaces(caseIndex) = nnz(followupGTMask);

        BlindFaces(caseIndex) = nnz(blindMask);
        PriorFaces(caseIndex) = nnz(priorMask);
        TemporalFaces(caseIndex) = nnz(temporalMask);

        BlindArea_cm2(caseIndex) = sum(localArea(blindMask));
        PriorArea_cm2(caseIndex) = sum(localArea(priorMask));
        TemporalArea_cm2(caseIndex) = sum(localArea(temporalMask));

        BlindThreshold(caseIndex) = blindThreshold;
        PriorThreshold(caseIndex) = priorThreshold;
        TemporalChangeThreshold(caseIndex) = temporalChangeThreshold;

        TemporalAddedFaces(caseIndex) = nnz(addMask);
        TemporalRemovedFaces(caseIndex) = nnz(removeMask);

        BlindRuntime_s(caseIndex) = blindRuntime;
        PriorRuntime_s(caseIndex) = priorRuntime;
        TemporalRuntime_s(caseIndex) = temporalRuntime;
    end
end

%% ============================================================
% 4. SAVE SUMMARY
% =============================================================

summaryTable = table( ...
    CaseID, ...
    Family, ...
    Severity, ...
    UseNormalization, ...
    ResidualBefore, ...
    ResidualAfter, ...
    ResidualRatio, ...
    MinChannelScale, ...
    MaxChannelScale, ...
    MaxAbsChannelOffset, ...
    GTFaces, ...
    BlindFaces, ...
    PriorFaces, ...
    TemporalFaces, ...
    BlindArea_cm2, ...
    PriorArea_cm2, ...
    TemporalArea_cm2, ...
    BlindThreshold, ...
    PriorThreshold, ...
    TemporalChangeThreshold, ...
    TemporalAddedFaces, ...
    TemporalRemovedFaces, ...
    BlindRuntime_s, ...
    PriorRuntime_s, ...
    TemporalRuntime_s);

writetable(summaryTable, summaryCsvFile);

%% ============================================================
% 5. SUMMARY REPORT
% =============================================================

fid = fopen(summaryReportFile, 'wt');

if fid == -1
    error('Could not write summary report: %s', summaryReportFile);
end

fprintf(fid, 'SELECTIVE NORMALIZED RECOVERY PILOT\n');
fprintf(fid, 'Generated: %s\n\n', ...
    char(datetime('now', ...
    'Format', 'yyyy-MM-dd HH:mm:ss')));

fprintf(fid, 'Locked normalization gate:\n');
fprintf(fid, '  min residual before: %.6f\n', minResidualBefore);
fprintf(fid, '  max residual ratio: %.6f\n', maxResidualRatio);
fprintf(fid, '  scale range: [%.6f, %.6f]\n', minScale, maxScale);
fprintf(fid, '  max abs offset: %.6f\n\n', maxAbsOffset);

for i = 1:nCases

    fprintf(fid, '[%s]\n', char(CaseID(i)));
    fprintf(fid, '  family: %s\n', char(Family(i)));
    fprintf(fid, '  severity: %s\n', char(Severity(i)));
    fprintf(fid, '  use normalization: %d\n', UseNormalization(i));
    fprintf(fid, '  residual ratio: %.9f\n', ResidualRatio(i));
    fprintf(fid, '  scale min/max: %.9f / %.9f\n', ...
        MinChannelScale(i), MaxChannelScale(i));
    fprintf(fid, '  max abs offset: %.9f\n', MaxAbsChannelOffset(i));
    fprintf(fid, '  GT faces: %d\n', GTFaces(i));
    fprintf(fid, '  Blind/Prior/Temporal faces: %d / %d / %d\n\n', ...
        BlindFaces(i), PriorFaces(i), TemporalFaces(i));
end

fprintf(fid, 'Summary CSV: %s\n', summaryCsvFile);

fclose(fid);

%% ============================================================
% 6. FINAL OUTPUT
% =============================================================

fprintf('\n============================================================\n');
fprintf('SELECTIVE NORMALIZED RECOVERY COMPLETE\n');
fprintf('============================================================\n');

disp(summaryTable);

fprintf('Summary CSV   : %s\n', summaryCsvFile);
fprintf('Summary report: %s\n', summaryReportFile);

fprintf('\nSTOP HERE after this step.\n');
fprintf(['Next: compare these predictions quantitatively against the raw ' ...
    'Stage 1J results before adding any Q/visibility logic.\n']);

end

%% ============================================================
% LOCAL FUNCTIONS
% =============================================================

function score = redness_score(rgb)

rgb = double(rgb);

score = ...
    rgb(:,1) - ...
    0.5 * (rgb(:,2) + rgb(:,3));

end

function threshold = otsu_threshold(x)

x = double(x(:));

xmin = min(x);
xmax = max(x);

if xmax <= xmin + eps
    threshold = xmin;
    return;
end

nBins = 256;
binEdges = linspace(xmin, xmax, nBins + 1);

counts = histcounts(x, binEdges);
counts = counts(:);

probability = counts / max(sum(counts), 1);
omega = cumsum(probability);

centres = 0.5 * ...
    (binEdges(1:end-1) + binEdges(2:end));

mu = cumsum(probability .* centres(:));
muTotal = mu(end);

denominator = omega .* (1 - omega);
denominator(denominator < eps) = eps;

betweenClassVariance = ...
    (muTotal * omega - mu).^2 ./ denominator;

[~, index] = max(betweenClassVariance);

threshold = centres(index);

end

function outputMask = keep_component_with_seed( ...
    G, candidateMask, seedIndex)

candidateMask = logical(candidateMask(:));
outputMask = false(size(candidateMask));

if seedIndex < 1 || ...
        seedIndex > numel(candidateMask) || ...
        ~candidateMask(seedIndex)
    return;
end

candidateIndices = find(candidateMask);

if isempty(candidateIndices)
    return;
end

subG = subgraph(G, candidateIndices);
componentLabel = conncomp(subG);

subSeed = find(candidateIndices == seedIndex, 1, 'first');

if isempty(subSeed)
    return;
end

targetComponent = componentLabel(subSeed);
keepSub = componentLabel == targetComponent;

outputMask(candidateIndices(keepSub)) = true;

end

function outputMask = keep_components_touching_seedmask( ...
    G, candidateMask, seedMask)

candidateMask = logical(candidateMask(:));
seedMask = logical(seedMask(:));

outputMask = false(size(candidateMask));

candidateIndices = find(candidateMask);

if isempty(candidateIndices)
    return;
end

subG = subgraph(G, candidateIndices);
componentLabel = conncomp(subG);

if isempty(componentLabel)
    return;
end

touchComponent = false(max(componentLabel),1);

seedCandidate = candidateMask & seedMask;

if any(seedCandidate)

    seedCandidateIndices = find(seedCandidate);

    [isPresent, location] = ...
        ismember(seedCandidateIndices, candidateIndices);

    location = location(isPresent);

    if ~isempty(location)
        touchComponent(componentLabel(location)) = true;
    end
end

keepSub = touchComponent(componentLabel);

outputMask(candidateIndices(keepSub)) = true;

end

function neighbourMask = neighbor_mask(G, seedMask)

seedMask = logical(seedMask(:));
neighbourMask = seedMask;

seedIndices = find(seedMask);

for k = 1:numel(seedIndices)

    n = neighbors(G, seedIndices(k));
    neighbourMask(n) = true;
end

end

function boundaryMask = boundary_mask_from_graph(mask, G)

mask = logical(mask(:));
boundaryMask = false(size(mask));

insideIndices = find(mask);

for k = 1:numel(insideIndices)

    idx = insideIndices(k);
    n = neighbors(G, idx);

    if isempty(n) || any(~mask(n))
        boundaryMask(idx) = true;
    end
end

end
