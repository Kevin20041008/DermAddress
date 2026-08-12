function inventory = sdt_01_audit_dataset()
%SDT_01_AUDIT_DATASET Inventory all OBJ scans under D:\data.
%
% This step does NOT parse the full mesh. It only checks file organization,
% matching textures, optional RealityCapture .rcInfo files, and writes a CSV.
%
% Run:
%   inventory = sdt_01_audit_dataset;

cfg = sdt_config();
assert(isfolder(cfg.dataRoot), 'Data root does not exist: %s', cfg.dataRoot);

outFolder = fullfile(cfg.workRoot, '_dataset_audit');
if ~isfolder(outFolder), mkdir(outFolder); end
csvFile = fullfile(outFolder, 'dataset_inventory.csv');
reportFile = fullfile(outFolder, 'dataset_inventory_report.txt');

fprintf('\n============================================================\n');
fprintf('SKIN DIGITAL TWIN - DATASET AUDIT\n');
fprintf('Data root: %s\n', cfg.dataRoot);
fprintf('============================================================\n');

objList = dir(fullfile(cfg.dataRoot, '**', '*.obj'));
if isempty(objList)
    error('No OBJ files were found recursively under: %s', cfg.dataRoot);
end

n = numel(objList);
caseName = strings(n,1);
scanBase = strings(n,1);
objPath = strings(n,1);
objGB = zeros(n,1);
texturePath = strings(n,1);
textureExists = false(n,1);
textureWidth = nan(n,1);
textureHeight = nan(n,1);
rcInfoPath = strings(n,1);
rcInfoExists = false(n,1);
mtlPath = strings(n,1);
mtlExists = false(n,1);

for k = 1:n
    folder = objList(k).folder;
    [~, base, ~] = fileparts(objList(k).name);
    [~, caseFolderName] = fileparts(folder);

    caseName(k) = string(caseFolderName);
    scanBase(k) = string(base);
    objPath(k) = string(fullfile(folder, objList(k).name));
    objGB(k) = objList(k).bytes / 1024^3;

    [texFile, texOK] = resolveTextureFile(folder, base);
    texturePath(k) = string(texFile);
    textureExists(k) = texOK;
    if texOK
        try
            info = imfinfo(texFile);
            textureWidth(k) = info.Width;
            textureHeight(k) = info.Height;
        catch
        end
    end

    rcFile = fullfile(folder, [base '.obj.rcInfo']);
    rcInfoPath(k) = string(rcFile);
    rcInfoExists(k) = isfile(rcFile);

    mFile = fullfile(folder, [base '.mtl']);
    mtlPath(k) = string(mFile);
    mtlExists(k) = isfile(mFile);
end

inventory = table(caseName, scanBase, objPath, objGB, textureExists, ...
    textureWidth, textureHeight, texturePath, rcInfoExists, rcInfoPath, ...
    mtlExists, mtlPath);

inventory = sortrows(inventory, {'caseName','scanBase'});
writetable(inventory, csvFile);

fid = fopen(reportFile, 'wt');
cleanup = onCleanup(@() closeIfValid(fid));
if fid ~= -1
    fprintf(fid, 'SKIN DIGITAL TWIN DATASET AUDIT\n');
    fprintf(fid, 'Generated: %s\n', char(datetime('now')));
    fprintf(fid, 'Data root: %s\n', cfg.dataRoot);
    fprintf(fid, 'OBJ scans found: %d\n', height(inventory));
    fprintf(fid, 'Scans with texture: %d\n', nnz(inventory.textureExists));
    fprintf(fid, 'Scans with rcInfo: %d\n', nnz(inventory.rcInfoExists));
    fprintf(fid, 'Scans with MTL: %d\n\n', nnz(inventory.mtlExists));
    fprintf(fid, 'Selected first test case:\n');
    fprintf(fid, '  caseName: %s\n', cfg.caseName);
    fprintf(fid, '  scanBase: %s\n', cfg.scanBase);
    fprintf(fid, '  OBJ: %s\n', cfg.objFile);
    fprintf(fid, '  texture: %s\n', cfg.textureFile);
    fprintf(fid, '  rcInfo: %s\n', cfg.rcInfoFile);
end

fprintf('OBJ scans found       : %d\n', height(inventory));
fprintf('With matching texture : %d\n', nnz(inventory.textureExists));
fprintf('With .obj.rcInfo      : %d\n', nnz(inventory.rcInfoExists));
fprintf('Inventory CSV         : %s\n', csvFile);
fprintf('Audit report          : %s\n', reportFile);

% Hard-check the selected test case.
assert(isfolder(cfg.caseFolder), 'Selected case folder is missing: %s', cfg.caseFolder);
assert(isfile(cfg.objFile), 'Selected OBJ is missing: %s', cfg.objFile);
assert(isfile(cfg.textureFile), ['Selected same-basename PNG is missing: %s\n' ...
    'Do not use the portrait JPG as the UV texture.'], cfg.textureFile);

fprintf('\nSelected test case is ready.\n');
fprintf('Next run: sdt_02_build_reference_cache\n');
fprintf('============================================================\n');

end

function [textureFile, ok] = resolveTextureFile(folder, base)
    candidates = { ...
        fullfile(folder, [base '.png']), ...
        fullfile(folder, [base '.jpg']), ...
        fullfile(folder, [base '.jpeg']), ...
        fullfile(folder, [base '.PNG']), ...
        fullfile(folder, [base '.JPG']), ...
        fullfile(folder, [base '.JPEG'])};
    textureFile = '';
    ok = false;
    for i = 1:numel(candidates)
        if isfile(candidates{i})
            textureFile = candidates{i};
            ok = true;
            return;
        end
    end

    % Fallback: inspect same-basename MTL map_Kd if present.
    mtlFile = fullfile(folder, [base '.mtl']);
    if isfile(mtlFile)
        txt = fileread(mtlFile);
        tokens = regexp(txt, '(?mi)^\s*map_Kd\s+(.+?)\s*$', 'tokens', 'once');
        if ~isempty(tokens)
            candidate = strtrim(tokens{1});
            candidate = strrep(candidate, '/', filesep);
            candidate = strrep(candidate, '\\', filesep);
            candidatePath = fullfile(folder, candidate);
            if isfile(candidatePath)
                textureFile = candidatePath;
                ok = true;
            end
        end
    end
end

function closeIfValid(fid)
    if fid ~= -1
        fclose(fid);
    end
end
