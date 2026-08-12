function sdt_02_build_reference_cache()
%SDT_02_BUILD_REFERENCE_CACHE Parse one textured OBJ and build reusable caches.
%
% Outputs:
%   geometry_cache.mat        V, F in centimetres
%   texture_cache.mat         VT, FT
%   surface_feature_cache.mat CenterXYZ, Area, RGB for every triangle
%
% Run only after sdt_01_audit_dataset succeeds.

cfg = sdt_config();
ensureFolder(cfg.cacheFolder);
ensureFolder(cfg.reportFolder);
ensureFolder(cfg.figureFolder);

assert(isfile(cfg.objFile), 'Missing OBJ: %s', cfg.objFile);
assert(isfile(cfg.textureFile), 'Missing texture: %s', cfg.textureFile);

objInfo = dir(cfg.objFile);
pngInfo = imfinfo(cfg.textureFile);

fprintf('\n============================================================\n');
fprintf('BUILD REFERENCE-SURFACE CACHE\n');
fprintf('Case : %s\n', cfg.caseName);
fprintf('Scan : %s\n', cfg.scanBase);
fprintf('OBJ  : %.3f GB\n', objInfo.bytes / 1024^3);
fprintf('Texture: %d x %d\n', pngInfo.Width, pngInfo.Height);
fprintf('============================================================\n');

%% 1) Parse OBJ if required.
cachesReady = isfile(cfg.geometryCacheFile) && isfile(cfg.textureCacheFile) && ...
    ~cfg.forceReparseOBJ;

if cachesReady
    fprintf('\nGeometry and texture caches already exist. Reusing them.\n');
else
    fprintf('\nCounting OBJ records (first pass)...\n');
    [nV, nVT, nF] = countOBJRecords(cfg.objFile, objInfo.bytes, ...
        cfg.progressLineInterval);

    fprintf('Preallocating arrays...\n');
    V  = zeros(nV, 3, 'single');
    VT = zeros(nVT, 2, 'single');
    F  = zeros(nF, 3, 'uint32');
    FT = zeros(nF, 3, 'uint32');

    fprintf('\nParsing complete OBJ (second pass)...\n');
    parseTimer = tic;
    [V, F, VT, FT, parseMeta] = parseCompleteOBJ(cfg.objFile, V, F, VT, FT, ...
        objInfo.bytes, cfg.progressLineInterval);
    parseSeconds = toc(parseTimer);

    if size(F,1) ~= size(FT,1)
        error('Geometry face count and texture-face count differ.');
    end

    rawMin = double(min(V, [], 1));
    rawMax = double(max(V, [], 1));
    rawExtent = rawMax - rawMin;
    [sourceUnit, scaleToCm] = resolveLengthUnit(cfg.sourceUnit, rawExtent);
    fprintf('\nDetected/selected source unit: %s\n', sourceUnit);
    fprintf('Scale to centimetres: %.8g\n', scaleToCm);
    fprintf('Raw extent: [%.6g %.6g %.6g]\n', rawExtent);

    V = V .* single(scaleToCm);
    cmMin = double(min(V, [], 1));
    cmMax = double(max(V, [], 1));
    cmExtent = cmMax - cmMin;
    fprintf('Extent in cm: [%.3f %.3f %.3f]\n', cmExtent);

    sourceMeta = struct();
    sourceMeta.caseName = cfg.caseName;
    sourceMeta.scanBase = cfg.scanBase;
    sourceMeta.objFile = cfg.objFile;
    sourceMeta.textureFile = cfg.textureFile;
    sourceMeta.rcInfoFile = cfg.rcInfoFile;
    sourceMeta.sourceBytes = objInfo.bytes;
    sourceMeta.vertexCount = size(V,1);
    sourceMeta.textureCoordinateCount = size(VT,1);
    sourceMeta.faceCount = size(F,1);
    sourceMeta.parseSeconds = parseSeconds;
    sourceMeta.rawMin = rawMin;
    sourceMeta.rawMax = rawMax;
    sourceMeta.rawExtent = rawExtent;
    sourceMeta.sourceUnit = sourceUnit;
    sourceMeta.scaleToCm = scaleToCm;
    sourceMeta.cmMin = cmMin;
    sourceMeta.cmMax = cmMax;
    sourceMeta.cmExtent = cmExtent;
    sourceMeta.createdTime = char(datetime('now','Format','yyyy-MM-dd HH:mm:ss'));
    sourceMeta.parseMeta = parseMeta;

    if isfile(cfg.rcInfoFile)
        sourceMeta.rcInfoText = fileread(cfg.rcInfoFile);
    else
        sourceMeta.rcInfoText = '';
    end

    fprintf('\nSaving geometry cache...\n');
    save(cfg.geometryCacheFile, 'V', 'F', 'sourceMeta', '-v7.3');
    fprintf('Saved: %s\n', cfg.geometryCacheFile);

    fprintf('Saving texture-coordinate cache...\n');
    save(cfg.textureCacheFile, 'VT', 'FT', 'sourceMeta', '-v7.3');
    fprintf('Saved: %s\n', cfg.textureCacheFile);

    clear V F VT FT;
end

%% 2) Validate geometry / texture cache dimensions.
gInfo = whos('-file', cfg.geometryCacheFile);
tInfo = whos('-file', cfg.textureCacheFile);
assertVariable(gInfo, 'V');
assertVariable(gInfo, 'F');
assertVariable(tInfo, 'VT');
assertVariable(tInfo, 'FT');

vInfo  = gInfo(strcmp({gInfo.name}, 'V'));
fInfo  = gInfo(strcmp({gInfo.name}, 'F'));
vtInfo = tInfo(strcmp({tInfo.name}, 'VT'));
ftInfo = tInfo(strcmp({tInfo.name}, 'FT'));

nVertices = vInfo.size(1);
nFaces = fInfo.size(1);
nTextureCoordinates = vtInfo.size(1);
nTextureFaces = ftInfo.size(1);
if nFaces ~= nTextureFaces
    error('F and FT contain different face counts.');
end

fprintf('\nCache dimensions:\n');
fprintf('V : %s x 3\n', formatInteger(nVertices));
fprintf('F : %s x 3\n', formatInteger(nFaces));
fprintf('VT: %s x 2\n', formatInteger(nTextureCoordinates));
fprintf('FT: %s x 3\n', formatInteger(nTextureFaces));

%% 3) Build per-triangle surface feature cache.
featureComplete = isCompleteFeatureCache(cfg.featureCacheFile, nFaces);
if cfg.forceRebuildFeatureCache || ~featureComplete
    if isfile(cfg.featureCacheFile)
        delete(cfg.featureCacheFile);
    end
    fprintf('\nBuilding per-triangle feature cache...\n');
    buildFullSurfaceFeatureCache(cfg.geometryCacheFile, cfg.textureCacheFile, ...
        cfg.textureFile, cfg.featureCacheFile, nFaces, cfg);
else
    fprintf('\nComplete feature cache already exists. Reusing it.\n');
end

%% 4) Write build report.
source = load(cfg.geometryCacheFile, 'sourceMeta');
metaLoad = load(cfg.featureCacheFile, 'featureMeta');
featureMeta = metaLoad.featureMeta;

fid = fopen(cfg.buildReportFile, 'wt');
cleanup = onCleanup(@() closeIfValid(fid));
if fid ~= -1
    fprintf(fid, 'REFERENCE CACHE BUILD REPORT\n');
    fprintf(fid, 'Generated: %s\n', char(datetime('now')));
    fprintf(fid, 'Case: %s\n', cfg.caseName);
    fprintf(fid, 'Scan: %s\n\n', cfg.scanBase);
    fprintf(fid, 'OBJ: %s\n', cfg.objFile);
    fprintf(fid, 'Texture: %s\n', cfg.textureFile);
    fprintf(fid, 'rcInfo: %s\n\n', cfg.rcInfoFile);
    fprintf(fid, 'Vertices: %d\n', nVertices);
    fprintf(fid, 'Faces: %d\n', nFaces);
    fprintf(fid, 'UV coordinates: %d\n', nTextureCoordinates);
    fprintf(fid, 'Texture faces: %d\n', nTextureFaces);
    fprintf(fid, 'Source unit: %s\n', source.sourceMeta.sourceUnit);
    fprintf(fid, 'Scale to cm: %.12g\n', source.sourceMeta.scaleToCm);
    fprintf(fid, 'Extent cm: %.9f %.9f %.9f\n', source.sourceMeta.cmExtent);
    fprintf(fid, 'Total integrated surface area: %.12f cm^2\n', ...
        featureMeta.totalSurfaceArea);
    fprintf(fid, 'Feature center min cm: %.9f %.9f %.9f\n', featureMeta.centerMin);
    fprintf(fid, 'Feature center max cm: %.9f %.9f %.9f\n', featureMeta.centerMax);
    fprintf(fid, '\nCaches:\n%s\n%s\n%s\n', cfg.geometryCacheFile, ...
        cfg.textureCacheFile, cfg.featureCacheFile);
end

fprintf('\nREFERENCE CACHE BUILD COMPLETED\n');
fprintf('Report: %s\n', cfg.buildReportFile);
fprintf('Next run: sdt_03_verify_reference_cache\n');
fprintf('============================================================\n');

end

%% ========================================================================
% Local helpers
%% ========================================================================
function ensureFolder(pathValue)
    if ~isfolder(pathValue), mkdir(pathValue); end
end

function assertVariable(info, variableName)
    if ~ismember(variableName, {info.name})
        error('Variable %s is missing from MAT file.', variableName);
    end
end

function [unitName, scaleToCm] = resolveLengthUnit(mode, rawExtent)
    mode = lower(string(mode));
    maxExtent = max(rawExtent);

    if mode ~= "auto"
        switch mode
            case "m"
                unitName = 'm'; scaleToCm = 100;
            case "cm"
                unitName = 'cm'; scaleToCm = 1;
            case "mm"
                unitName = 'mm'; scaleToCm = 0.1;
            otherwise
                error('cfg.sourceUnit must be auto, m, cm, or mm.');
        end
        return;
    end

    % Conservative body-scan heuristic. We print the result for confirmation.
    if maxExtent >= 0.3 && maxExtent <= 3.5
        unitName = 'm'; scaleToCm = 100;
    elseif maxExtent >= 30 && maxExtent <= 350
        unitName = 'cm'; scaleToCm = 1;
    elseif maxExtent >= 300 && maxExtent <= 3500
        unitName = 'mm'; scaleToCm = 0.1;
    else
        error(['Could not infer coordinate unit from max extent %.6g.\n' ...
            'Open sdt_config.m and set cfg.sourceUnit manually to m, cm, or mm.'], ...
            maxExtent);
    end
end

function [nV, nVT, nF] = countOBJRecords(filename, fileBytes, interval)
    fid = fopen(filename, 'rt');
    if fid == -1, error('Unable to open OBJ: %s', filename); end
    cleanup = onCleanup(@() fclose(fid));

    nV = 0; nVT = 0; nF = 0; lineNumber = 0; lastReport = 0;
    while true
        lineText = fgetl(fid);
        if ~ischar(lineText), break; end
        lineNumber = lineNumber + 1;
        p = firstNonSpace(lineText);
        if p == 0 || lineText(p) == '#', continue; end

        if lineText(p) == 'v'
            if p < length(lineText) && isspace(lineText(p+1))
                nV = nV + 1;
            elseif p+2 <= length(lineText) && lineText(p+1) == 't' && isspace(lineText(p+2))
                nVT = nVT + 1;
            end
        elseif lineText(p) == 'f' && p < length(lineText) && isspace(lineText(p+1))
            nF = nF + 1;
        end

        if lineNumber - lastReport >= interval
            fprintf('\rCounting %6.2f%% | v %s | vt %s | f %s', ...
                100 * double(ftell(fid)) / double(fileBytes), ...
                formatInteger(nV), formatInteger(nVT), formatInteger(nF));
            lastReport = lineNumber;
        end
    end
    fprintf('\rCounting 100.00%% | v %s | vt %s | f %s\n', ...
        formatInteger(nV), formatInteger(nVT), formatInteger(nF));
end

function [V, F, VT, FT, meta] = parseCompleteOBJ(filename, V, F, VT, FT, ...
        fileBytes, interval)
    fid = fopen(filename, 'rt');
    if fid == -1, error('Unable to open OBJ: %s', filename); end
    cleanup = onCleanup(@() fclose(fid));

    vCount = 0; vtCount = 0; fCount = 0; lineNumber = 0; lastReport = 0;
    while true
        lineText = fgetl(fid);
        if ~ischar(lineText), break; end
        lineNumber = lineNumber + 1;
        p = firstNonSpace(lineText);
        if p == 0 || lineText(p) == '#', continue; end

        if lineText(p) == 'v' && p < length(lineText) && isspace(lineText(p+1))
            values = sscanf(lineText(p+1:end), '%f', 3);
            if numel(values) < 3, error('Invalid vertex at OBJ line %d.', lineNumber); end
            vCount = vCount + 1;
            if vCount > size(V,1), error('More v records than allocated.'); end
            V(vCount,:) = single(values(1:3).');

        elseif lineText(p) == 'v' && p+2 <= length(lineText) && ...
                lineText(p+1) == 't' && isspace(lineText(p+2))
            values = sscanf(lineText(p+2:end), '%f', 2);
            if numel(values) < 2, error('Invalid texture coordinate at line %d.', lineNumber); end
            vtCount = vtCount + 1;
            if vtCount > size(VT,1), error('More vt records than allocated.'); end
            VT(vtCount,:) = single(values(1:2).');

        elseif lineText(p) == 'f' && p < length(lineText) && isspace(lineText(p+1))
            fCount = fCount + 1;
            if fCount > size(F,1), error('More face records than allocated.'); end
            [geoIndices, uvIndices] = parseTriangleVVT(lineText, p+1, ...
                vCount, vtCount, lineNumber);
            F(fCount,:) = geoIndices;
            FT(fCount,:) = uvIndices;
        end

        if lineNumber - lastReport >= interval
            fprintf('\rParsing %6.2f%% | v %s | vt %s | f %s', ...
                100 * double(ftell(fid)) / double(fileBytes), ...
                formatInteger(vCount), formatInteger(vtCount), formatInteger(fCount));
            lastReport = lineNumber;
        end
    end

    fprintf('\rParsing 100.00%% | v %s | vt %s | f %s\n', ...
        formatInteger(vCount), formatInteger(vtCount), formatInteger(fCount));

    V = V(1:vCount,:);
    F = F(1:fCount,:);
    VT = VT(1:vtCount,:);
    FT = FT(1:fCount,:);

    meta.lineCount = lineNumber;
    meta.vertexCount = vCount;
    meta.textureCoordinateCount = vtCount;
    meta.faceCount = fCount;
end

function [geoIndices, uvIndices] = parseTriangleVVT(lineText, startPosition, ...
        currentVCount, currentVTCount, lineNumber)
    geoIndices = zeros(1,3,'uint32');
    uvIndices = zeros(1,3,'uint32');
    p = startPosition;
    n = length(lineText);

    for corner = 1:3
        while p <= n && isspace(lineText(p)), p = p + 1; end
        if p > n, error('Face has fewer than 3 corners at line %d.', lineNumber); end

        [vIndex, p, validV] = parseSignedInteger(lineText, p);
        if ~validV || p > n || lineText(p) ~= '/'
            error('Expected v/vt or v/vt/vn triangle at line %d.', lineNumber);
        end
        p = p + 1;
        [vtIndex, p, validVT] = parseSignedInteger(lineText, p);
        if ~validVT, error('Missing vt index at line %d.', lineNumber); end

        if vIndex < 0, vIndex = currentVCount + vIndex + 1; end
        if vtIndex < 0, vtIndex = currentVTCount + vtIndex + 1; end
        if vIndex < 1 || vIndex > currentVCount
            error('Invalid v index %d at line %d.', vIndex, lineNumber);
        end
        if vtIndex < 1 || vtIndex > currentVTCount
            error('Invalid vt index %d at line %d.', vtIndex, lineNumber);
        end

        geoIndices(corner) = uint32(vIndex);
        uvIndices(corner) = uint32(vtIndex);

        % Skip optional /vn and any remaining token characters.
        while p <= n && ~isspace(lineText(p)) && lineText(p) ~= '#'
            p = p + 1;
        end
    end

    while p <= n && isspace(lineText(p)), p = p + 1; end
    if p <= n && lineText(p) ~= '#'
        error('Only triangular faces are supported; extra corner at line %d.', lineNumber);
    end
end

function [value, nextPosition, isValid] = parseSignedInteger(textLine, startPosition)
    n = length(textLine); p = startPosition; signValue = 1;
    if p <= n && textLine(p) == '-'
        signValue = -1; p = p + 1;
    elseif p <= n && textLine(p) == '+'
        p = p + 1;
    end
    integerValue = 0; hasDigit = false;
    while p <= n && textLine(p) >= '0' && textLine(p) <= '9'
        integerValue = integerValue * 10 + double(textLine(p) - '0');
        p = p + 1; hasDigit = true;
    end
    value = signValue * integerValue;
    nextPosition = p;
    isValid = hasDigit;
end

function position = firstNonSpace(lineText)
    position = 0;
    for k = 1:length(lineText)
        if ~isspace(lineText(k)), position = k; return; end
    end
end

function buildFullSurfaceFeatureCache(geometryFile, textureFile, pngFile, ...
        outputFile, nFaces, cfg)
    if isfile(outputFile), delete(outputFile); end

    fprintf('Reading complete texture image...\n');
    textureImage = imread(pngFile);
    if ~isa(textureImage,'uint8'), textureImage = convertToUint8(textureImage); end
    if ndims(textureImage) == 2
        textureImage = repmat(textureImage,1,1,3);
    elseif size(textureImage,3) > 3
        textureImage = textureImage(:,:,1:3);
    end

    geometryMat = matfile(geometryFile);
    textureMat = matfile(textureFile);
    fprintf('Loading complete V and VT arrays for indexed access...\n');
    vLoad = load(geometryFile,'V');
    vtLoad = load(textureFile,'VT');
    Vfull = vLoad.V;
    VTfull = vtLoad.VT;
    clear vLoad vtLoad;

    src = load(geometryFile,'sourceMeta');
    featureMeta = struct();
    featureMeta.faceCount = nFaces;
    featureMeta.lengthUnit = 'cm';
    featureMeta.areaUnit = 'cm^2';
    featureMeta.sourceUnit = src.sourceMeta.sourceUnit;
    featureMeta.scaleToCm = src.sourceMeta.scaleToCm;
    featureMeta.textureSize = size(textureImage);
    featureMeta.createdTime = char(datetime('now','Format','yyyy-MM-dd HH:mm:ss'));
    save(outputFile,'featureMeta','-v7.3');

    outputMat = matfile(outputFile,'Writable',true);
    outputMat.CenterXYZ(nFaces,3) = single(0);
    outputMat.Area(nFaces,1) = single(0);
    outputMat.RGB(nFaces,3) = uint8(0);

    centerMin = [Inf Inf Inf];
    centerMax = [-Inf -Inf -Inf];
    totalArea = 0;
    numberBlocks = ceil(nFaces / cfg.faceBlockSize);
    timerValue = tic;

    for blockIndex = 1:numberBlocks
        firstFace = (blockIndex-1) * cfg.faceBlockSize + 1;
        lastFace = min(blockIndex * cfg.faceBlockSize, nFaces);
        rows = firstFace:lastFace;

        faceBlock = geometryMat.F(rows,:);
        textureFaceBlock = textureMat.FT(rows,:);
        p1 = Vfull(double(faceBlock(:,1)),:);
        p2 = Vfull(double(faceBlock(:,2)),:);
        p3 = Vfull(double(faceBlock(:,3)),:);

        centers = (p1+p2+p3) ./ single(3);
        crossVectors = cross(p2-p1,p3-p1,2);
        areas = single(0.5) .* sqrt(sum(crossVectors .* crossVectors,2));

        uv1 = VTfull(double(textureFaceBlock(:,1)),:);
        uv2 = VTfull(double(textureFaceBlock(:,2)),:);
        uv3 = VTfull(double(textureFaceBlock(:,3)),:);

        if cfg.useBilinearTextureSampling
            rgb1 = sampleTextureBilinear(textureImage,uv1,cfg.flipTextureV);
            rgb2 = sampleTextureBilinear(textureImage,uv2,cfg.flipTextureV);
            rgb3 = sampleTextureBilinear(textureImage,uv3,cfg.flipTextureV);
        else
            rgb1 = sampleTextureNearest(textureImage,uv1,cfg.flipTextureV);
            rgb2 = sampleTextureNearest(textureImage,uv2,cfg.flipTextureV);
            rgb3 = sampleTextureNearest(textureImage,uv3,cfg.flipTextureV);
        end

        rgbFaces = uint8(round((single(rgb1)+single(rgb2)+single(rgb3))/3));
        outputMat.CenterXYZ(rows,:) = centers;
        outputMat.Area(rows,1) = areas;
        outputMat.RGB(rows,:) = rgbFaces;

        centerMin = min(centerMin,double(min(centers,[],1)));
        centerMax = max(centerMax,double(max(centers,[],1)));
        totalArea = totalArea + sum(double(areas));

        elapsed = toc(timerValue);
        fraction = lastFace / nFaces;
        remaining = elapsed / max(fraction,eps) - elapsed;
        fprintf('\rFeature cache %6.2f%% | %s/%s | remaining %.1f min', ...
            100*fraction, formatInteger(lastFace), formatInteger(nFaces), remaining/60);
    end
    fprintf('\n');

    featureMeta.centerMin = centerMin;
    featureMeta.centerMax = centerMax;
    featureMeta.totalSurfaceArea = totalArea;
    featureMeta.completedTime = char(datetime('now','Format','yyyy-MM-dd HH:mm:ss'));
    outputMat.featureMeta = featureMeta;
end

function tf = isCompleteFeatureCache(featureFile, expectedFaces)
    tf = false;
    if ~isfile(featureFile), return; end
    try
        info = whos('-file',featureFile); names = {info.name};
        required = {'CenterXYZ','Area','RGB','featureMeta'};
        if ~all(ismember(required,names)), return; end
        cInfo = info(strcmp(names,'CenterXYZ'));
        aInfo = info(strcmp(names,'Area'));
        rInfo = info(strcmp(names,'RGB'));
        if isempty(cInfo)||isempty(aInfo)||isempty(rInfo), return; end
        if ~isequal(cInfo.size,[expectedFaces,3]) || ...
                ~isequal(aInfo.size,[expectedFaces,1]) || ...
                ~isequal(rInfo.size,[expectedFaces,3])
            return;
        end
        metaData = load(featureFile,'featureMeta');
        tf = isfield(metaData,'featureMeta') && ...
            isfield(metaData.featureMeta,'completedTime') && ...
            isfield(metaData.featureMeta,'totalSurfaceArea');
    catch
        tf = false;
    end
end

function rgb = sampleTextureNearest(textureImage,uv,flipV)
    h = size(textureImage,1); w = size(textureImage,2);
    u = min(max(single(uv(:,1)),0),1);
    v = min(max(single(uv(:,2)),0),1);
    if flipV, v = 1-v; end
    c = 1 + round(u*single(w-1));
    r = 1 + round(v*single(h-1));
    idx = sub2ind([h,w],double(r),double(c));
    red=textureImage(:,:,1); green=textureImage(:,:,2); blue=textureImage(:,:,3);
    rgb=[red(idx),green(idx),blue(idx)];
end

function rgb = sampleTextureBilinear(textureImage,uv,flipV)
    h=size(textureImage,1); w=size(textureImage,2);
    u=min(max(single(uv(:,1)),0),1);
    v=min(max(single(uv(:,2)),0),1);
    if flipV, v=1-v; end
    x=1+u*single(w-1); y=1+v*single(h-1);
    x0=floor(x); y0=floor(y);
    x1=min(x0+1,single(w)); y1=min(y0+1,single(h));
    dx=x-x0; dy=y-y0;
    i00=sub2ind([h,w],double(y0),double(x0));
    i10=sub2ind([h,w],double(y0),double(x1));
    i01=sub2ind([h,w],double(y1),double(x0));
    i11=sub2ind([h,w],double(y1),double(x1));
    w00=(1-dx).*(1-dy); w10=dx.*(1-dy);
    w01=(1-dx).*dy; w11=dx.*dy;
    rgb=zeros(size(uv,1),3,'uint8');
    for channel=1:3
        plane=textureImage(:,:,channel);
        value=w00.*single(plane(i00))+w10.*single(plane(i10))+ ...
            w01.*single(plane(i01))+w11.*single(plane(i11));
        rgb(:,channel)=uint8(round(min(max(value,0),255)));
    end
end

function outputImage = convertToUint8(inputImage)
    if isa(inputImage,'uint8')
        outputImage=inputImage;
    elseif isa(inputImage,'uint16')
        outputImage=uint8(round(double(inputImage)/65535*255));
    elseif islogical(inputImage)
        outputImage=uint8(inputImage)*255;
    else
        values=double(inputImage);
        if max(values(:))<=1
            outputImage=uint8(round(255*min(max(values,0),1)));
        else
            outputImage=uint8(round(min(max(values,0),255)));
        end
    end
end

function outputText = formatInteger(inputNumber)
    outputText=sprintf('%.0f',double(inputNumber));
    for position=length(outputText)-3:-3:1
        outputText=[outputText(1:position),',',outputText(position+1:end)]; %#ok<AGROW>
    end
end

function closeIfValid(fid)
    if fid ~= -1, fclose(fid); end
end
