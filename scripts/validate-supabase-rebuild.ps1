[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$script:ProjectId = $null
$script:TempRoot = $null
$script:SupabaseCli = $null

function Quote-SqlLiteral([string]$Value) {
    return "'" + $Value.Replace("'", "''") + "'"
}

function Get-IndexSignature([string]$Sql, [string]$IndexName) {
    $escapedName = [regex]::Escape($IndexName)
    $statementMatch = [regex]::Match($Sql, '(?is)CREATE\s+(?:UNIQUE\s+)?INDEX\s+(?:IF\s+NOT\s+EXISTS\s+)?(?:"' + $escapedName + '"|' + $escapedName + ')(?=\s|ON\b)(?<statement>.*?);')
    if (-not $statementMatch.Success) { return $null }
    $targetMatch = [regex]::Match($statementMatch.Groups['statement'].Value, '(?is)\bON\s+(?:"public"\.|public\.)?"?(?<table>[a-z_][a-z0-9_]*)"?(?:\s+USING\s+(?:"btree"|btree))?\s*\((?<columns>[^)]*)\)')
    if (-not $targetMatch.Success) { return $null }
    $columns = $targetMatch.Groups['columns'].Value.ToLowerInvariant().Replace('"', '') -replace '\s+', ''
    return $targetMatch.Groups['table'].Value.ToLowerInvariant() + '|' + $columns
}

function Get-FunctionArgumentList([string]$Sql, [int]$OpeningParen) {
    $depth = 0
    $inSingleQuote = $false
    $inDoubleQuote = $false
    $argumentStart = $OpeningParen + 1
    $arguments = [System.Collections.Generic.List[string]]::new()
    for ($i = $OpeningParen; $i -lt $Sql.Length; $i++) {
        $char = $Sql[$i]
        if ($inSingleQuote) {
            if ($char -eq "'" -and $i + 1 -lt $Sql.Length -and $Sql[$i + 1] -eq "'") { $i++; continue }
            if ($char -eq "'") { $inSingleQuote = $false }
            continue
        }
        if ($inDoubleQuote) {
            if ($char -eq '"') { $inDoubleQuote = $false }
            continue
        }
        if ($char -eq "'") { $inSingleQuote = $true; continue }
        if ($char -eq '"') { $inDoubleQuote = $true; continue }
        if ($char -eq '(') { $depth++; continue }
        if ($char -eq ')') {
            if ($depth -eq 1) {
                $last = $Sql.Substring($argumentStart, $i - $argumentStart).Trim()
                if ($last) { $arguments.Add($last) }
                return (ConvertTo-Json -InputObject $arguments.ToArray() -Compress)
            }
            $depth--
            continue
        }
        if ($depth -eq 1 -and $char -eq ',') {
            $arguments.Add($Sql.Substring($argumentStart, $i - $argumentStart).Trim())
            $argumentStart = $i + 1
        }
    }
    throw 'Unclosed function argument list in schema source.'
}

function Convert-FunctionArgumentToType([string]$Argument) {
    $inputArgument = ($Argument -split '(?i)\s+DEFAULT\s+|=', 2)[0].Trim()
    $inputArgument = $inputArgument -replace '^(?i)(INOUT|IN|OUT|VARIADIC)\s+', ''
    $parts = Split-FunctionArgumentDeclaration $inputArgument
    $typeName = $parts.Type
    $typeName = $typeName.Replace('"', '').Trim().ToLowerInvariant()
    $typeName = $typeName -replace '\(\s*\d+(?:\s*,\s*\d+)*\s*\)', ''
    $typeName = $typeName -replace '\s+', ' '
    return $typeName
}

function Get-FunctionArgumentName([string]$Argument) {
    # FunctionArgumentList has already split the SQL declaration at top-level
    # commas while respecting quotes and nested type syntax. Read only its
    # leading identifier (including a quoted identifier); do not derive a
    # regprocedure identity from pg_get_function_arguments text.
    $inputArgument = ($Argument -split '(?i)\s+DEFAULT\s+|=', 2)[0].Trim()
    $inputArgument = $inputArgument -replace '^(?i)(INOUT|IN|OUT|VARIADIC)\s+', ''
    $parts = Split-FunctionArgumentDeclaration $inputArgument
    return $parts.Name
}

function Split-FunctionArgumentDeclaration([string]$Declaration) {
    # Split only the optional leading argument name from its type. The top-level
    # argument splitter already protects commas inside arrays, typmods and
    # composite declarations. Built-in multiword type prefixes remain types;
    # schema-qualified/custom and quoted type names are retained intact.
    $text = $Declaration.Trim()
    $mode = 'IN'
    $modeMatch = [regex]::Match($text, '^(?i)(INOUT|IN|OUT|VARIADIC)\s+')
    if ($modeMatch.Success) {
        $mode = $modeMatch.Groups[1].Value.ToUpperInvariant()
        $text = $text.Substring($modeMatch.Length).TrimStart()
    }
    $leading = [regex]::Match($text, '^(?:"(?<quoted>(?:[^"]|"")+)"|(?<plain>[a-z_][a-z0-9_$]*))(?=\s)(?<rest>\s+.+)$')
    if (-not $leading.Success) { return [pscustomobject]@{ Mode = $mode; Name = $null; Type = $text } }
    $first = if ($leading.Groups['quoted'].Success) { $leading.Groups['quoted'].Value.Replace('""','"') } else { $leading.Groups['plain'].Value }
    $rest = $leading.Groups['rest'].Value.Trim()
    $builtInTypeStarts = @('smallint','int','integer','bigint','decimal','numeric','real','double','smallserial','serial','bigserial','text','varchar','character','char','bit','boolean','bool','bytea','date','time','timetz','timestamp','timestamptz','interval','json','jsonb','record','void','trigger','xml','inet','cidr','macaddr','uuid','anyelement','anyarray','anycompatible','regclass','regtype')
    if ($first.ToLowerInvariant() -in $builtInTypeStarts) { return [pscustomobject]@{ Mode = $mode; Name = $null; Type = $text } }
    return [pscustomobject]@{ Mode = $mode; Name = $first.ToLowerInvariant(); Type = $rest }
}

function ConvertTo-SqlIntegerLiteral([object]$Value) {
    if ($null -eq $Value) { return 'NULL::integer' }
    return ([int]$Value).ToString([System.Globalization.CultureInfo]::InvariantCulture) + '::integer'
}

function Convert-SqlColumnDeclaration([string]$Declaration) {
    $decl = $Declaration.Trim().TrimEnd(',').Trim()
    $typeMatch = [regex]::Match($decl, '^(?:"(?<quoted>[^"]+)"|(?<plain>[a-z][a-z0-9_]*(?:\s+(?:with|without)\s+time\s+zone|\s+varying|\s+precision)?(?:\s*\([^)]*\))?(?:\[\])?))(?:\s+(?<attributes>.*))?$', 'IgnoreCase')
    if (-not $typeMatch.Success) { throw "Cannot parse column declaration (type): $Declaration" }
    $rawType = if ($typeMatch.Groups['quoted'].Success) { $typeMatch.Groups['quoted'].Value } else { $typeMatch.Groups['plain'].Value }
    $baseType = (($rawType -replace '\s*\([^)]*\)', '') -replace '\s+', ' ').Trim().ToLowerInvariant()
    $typeModifier = [regex]::Match($rawType, '\((?<values>[^)]*)\)')
    $characterMaximumLength = $null
    $numericPrecision = $null
    $numericScale = $null
    $dateTimePrecision = $null
    if ($typeModifier.Success) {
        $modifierValues = @($typeModifier.Groups['values'].Value.Split(',') | ForEach-Object { [int]$_.Trim() })
        if ($baseType -in @('character varying','varchar')) { $characterMaximumLength = $modifierValues[0] }
        elseif ($baseType -eq 'numeric') {
            $numericPrecision = $modifierValues[0]
            $numericScale = if ($modifierValues.Count -gt 1) { $modifierValues[1] } else { 0 }
        } elseif ($baseType -match '^(timestamp|timestamptz|timestamp with time zone|timestamp without time zone)$') {
            $dateTimePrecision = $modifierValues[0]
        } else {
            throw "Unsupported type modifier in column declaration: $Declaration"
        }
    }
    $typeInfo = switch ($baseType) {
        'uuid' { @('uuid','uuid'); break }
        'text' { @('text','text'); break }
        'numeric' { @('numeric','numeric'); break }
        'integer' { @('integer','int4'); break }
        'int4' { @('integer','int4'); break }
        'bigint' { @('bigint','int8'); break }
        'int8' { @('bigint','int8'); break }
        'smallint' { @('smallint','int2'); break }
        'int2' { @('smallint','int2'); break }
        'boolean' { @('boolean','bool'); break }
        'bool' { @('boolean','bool'); break }
        'date' { @('date','date'); break }
        'jsonb' { @('jsonb','jsonb'); break }
        'json' { @('json','json'); break }
        'bytea' { @('bytea','bytea'); break }
        'real' { @('real','float4'); break }
        'double precision' { @('double precision','float8'); break }
        'timestamp with time zone' { @('timestamp with time zone','timestamptz'); break }
        'timestamptz' { @('timestamp with time zone','timestamptz'); break }
        'timestamp without time zone' { @('timestamp without time zone','timestamp'); break }
        'timestamp' { @('timestamp without time zone','timestamp'); break }
        'character varying' { @('character varying','varchar'); break }
        'varchar' { @('character varying','varchar'); break }
        default { throw "Unsupported column type '$rawType' in declaration: $Declaration" }
    }
    $attributes = if ($typeMatch.Groups['attributes'].Success) { $typeMatch.Groups['attributes'].Value.Trim() } else { '' }
    $identityMatch = [regex]::Match($attributes, '(?i)GENERATED\s+(ALWAYS|BY\s+DEFAULT)\s+AS\s+IDENTITY')
    $generatedMatch = [regex]::Match($attributes, '(?i)GENERATED\s+ALWAYS\s+AS\s*\(')
    $defaultMatch = [regex]::Match($attributes, '(?is)\bDEFAULT\s+(?<expression>.*?)(?=\s+(?:NOT\s+NULL|NULL|UNIQUE|PRIMARY\s+KEY|CHECK|REFERENCES|CONSTRAINT)\b|$)')
    $defaultExpression = if ($defaultMatch.Success) { $defaultMatch.Groups['expression'].Value.Trim().TrimEnd(',').Trim() } else { '' }
    $defaultMarker = ''
    $defaultMarkerKind = 'none'
    if ($defaultMatch.Success) {
        $literal = [regex]::Match($defaultExpression, "^(?:\s*\(\s*)*'(?:''|[^'])*'")
        if ($literal.Success) {
            $defaultMarker = [regex]::Match($literal.Value, "'(?:''|[^'])*'").Value
            $defaultMarkerKind = 'literal'
        } elseif ($defaultExpression -match '^(?i)(?:\s*\(\s*)*(true|false|null|current_date|current_timestamp)\b') {
            $defaultMarker = $Matches[1].ToLowerInvariant()
            $defaultMarkerKind = 'keyword'
        } elseif ($defaultExpression -match '^(?:\s*\(\s*)*(?<number>-?\d+(?:\.\d+)?)') {
            $defaultMarker = $Matches.number
            $defaultMarkerKind = 'number'
        } elseif ($defaultExpression -match '^(?:\s*\(\s*)*(?:(?:"(?<quoted_schema>[^"]+)"|(?<plain_schema>[a-z_][a-z0-9_$]*))\s*\.\s*)?(?:"(?<quoted_function>[^"]+)"|(?<plain_function>[a-z_][a-z0-9_$]*))\s*\(') {
            $functionName = if ($Matches.quoted_function) { $Matches.quoted_function } else { $Matches.plain_function.ToLowerInvariant() }
            $defaultMarker = $functionName + '('
            $defaultMarkerKind = 'function'
        } else {
            throw "Cannot safely represent DEFAULT expression '$defaultExpression' in column declaration: $Declaration"
        }
    }
    $generationExpression = ''
    if ($generatedMatch.Success) {
        $expressionStart = $generatedMatch.Index + $generatedMatch.Length
        $depth = 1
        for ($i = $expressionStart; $i -lt $attributes.Length; $i++) {
            if ($attributes[$i] -eq '(') { $depth++ }
            elseif ($attributes[$i] -eq ')') {
                $depth--
                if ($depth -eq 0) { $generationExpression = $attributes.Substring($expressionStart, $i - $expressionStart).Trim(); break }
            }
        }
        if (-not $generationExpression) { throw "Cannot parse GENERATED expression in column declaration: $Declaration" }
    }
    [pscustomobject]@{
        DataType = $typeInfo[0]
        UdtName = $typeInfo[1]
        CharacterMaximumLength = $characterMaximumLength
        NumericPrecision = $numericPrecision
        NumericScale = $numericScale
        DateTimePrecision = $dateTimePrecision
        Nullable = -not ($attributes -match '(?i)\bNOT\s+NULL\b|\bPRIMARY\s+KEY\b')
        HasDefault = $defaultMatch.Success
        DefaultMarker = $defaultMarker
        DefaultMarkerKind = $defaultMarkerKind
        IsIdentity = $identityMatch.Success
        IdentityGeneration = if ($identityMatch.Success) { ($identityMatch.Groups[1].Value -replace '\s+', ' ').ToUpperInvariant() } else { '' }
        IsGenerated = $generatedMatch.Success
        HasGenerationExpression = $generatedMatch.Success
        GenerationExpression = if ($generatedMatch.Success) { (($generationExpression.Replace('"','') -replace '\s+', '').ToLowerInvariant()) } else { '' }
    }
}

function Write-RetentionInstructions {
    if (-not $script:TempRoot -or -not $script:ProjectId) { return }
    Write-Host ''
    Write-Host "Retained isolated project_id: $script:ProjectId"
    Write-Host "Retained directory: $script:TempRoot"
    Write-Host "To stop only this stack, run:"
    Write-Host "  `"$script:SupabaseCli`" stop --workdir `"$script:TempRoot`""
    Write-Host 'This command does not remove volumes. Do not use docker system prune.'
}

function Invoke-ExternalCommandCapture(
    [string]$FilePath,
    [string[]]$ArgumentList,
    [string]$StandardErrorPath
) {
    $originalErrorActionPreference = $ErrorActionPreference
    try {
        # Windows PowerShell 5.1 turns native stderr records into PowerShell
        # errors when the preference is Stop. Redirect stderr to its own file
        # while keeping stdout in the pipeline and preserve the native exit code.
        $ErrorActionPreference = 'Continue'
        $stdoutLines = @(& $FilePath @ArgumentList 2> $StandardErrorPath)
        $exitCode = $LASTEXITCODE
        $stdoutText = $stdoutLines -join [Environment]::NewLine
        $stderrText = if (Test-Path -LiteralPath $StandardErrorPath -PathType Leaf) {
            Get-Content -LiteralPath $StandardErrorPath -Raw
        } else {
            ''
        }
        [pscustomobject]@{
            StdOut = [string]$stdoutText
            StdErr = [string]$stderrText
            ExitCode = [int]$exitCode
        }
    } finally {
        $ErrorActionPreference = $originalErrorActionPreference
    }
}

try {
    $repoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
    $script:SupabaseCli = Join-Path $repoRoot 'node_modules\.bin\supabase.cmd'
    $sourceSupabase = Join-Path $repoRoot 'supabase'
    $sourceConfig = Join-Path $sourceSupabase 'config.jsonc'
    $sourceSnapshot = Join-Path $sourceSupabase 'recovery\remote_public_schema.sql'
    $sourceMigrations = Join-Path $sourceSupabase 'migrations'
    $sourceTests = Join-Path $sourceSupabase 'tests'

    if (-not (Test-Path -LiteralPath $script:SupabaseCli)) {
        throw "Supabase CLI was not found at $script:SupabaseCli. Run npm install first."
    }
    if (-not (Get-Command docker -ErrorAction SilentlyContinue)) {
        throw 'Docker CLI is required. This script has not changed or reset the current local database.'
    }
    if (-not (Test-Path -LiteralPath $sourceConfig) -or -not (Test-Path -LiteralPath $sourceSnapshot)) {
        throw 'Expected Supabase config or recovery snapshot is missing.'
    }
    if (-not (Test-Path -LiteralPath $sourceMigrations) -or -not (Test-Path -LiteralPath $sourceTests)) {
        throw 'Expected migration or pgTAP test directory is missing.'
    }

    $nodeCommand = Get-Command node -ErrorAction SilentlyContinue
    if (-not $nodeCommand) { throw 'Node.js is required; install Node before creating a temporary project.' }
    $json5Package = Join-Path $repoRoot 'node_modules\json5'
    if (-not (Test-Path -LiteralPath $json5Package)) {
        throw "JSON5 package was not found at $json5Package; run npm install before creating a temporary project."
    }
    $sourceSettingsScript = @'
const fs = require('node:fs');
const JSON5 = require(require.resolve(process.argv[2]));
const c = JSON5.parse(fs.readFileSync(process.argv[1], 'utf8'));
const port = (value, fallback, label) => {
  if (value === undefined || value === null) return fallback;
  if (!Number.isInteger(value) || value < 1 || value > 65535) throw new Error(`Invalid ${label}: ${value}`);
  return value;
};
process.stdout.write(JSON.stringify({
  project_id: c.project_id,
  api: port(c.api.port, null, 'api.port'),
  db: port(c.db.port, null, 'db.port'),
  shadow: port(c.db.shadow_port, null, 'db.shadow_port'),
  studio: port(c.studio.port, null, 'studio.port'),
  smtpWeb: port(c.local_smtp.port, null, 'local_smtp.port'),
  smtp: port(c.local_smtp.smtp_port, 54325, 'local_smtp.smtp_port'),
  pop3: port(c.local_smtp.pop3_port, 54326, 'local_smtp.pop3_port'),
  pooler: port(c.db.pooler.port, null, 'db.pooler.port'),
  analytics: port(c.analytics.port, null, 'analytics.port'),
  vector: port(c.analytics.vector_port, 54328, 'analytics.vector_port'),
  inspector: port(c.edge_runtime.inspector_port, null, 'edge_runtime.inspector_port')
}));
'@
    $sourceSettingsJson = & $nodeCommand.Source -e $sourceSettingsScript $sourceConfig $json5Package
    if ($LASTEXITCODE -ne 0) { throw 'Node/JSON5 could not interpret the source Supabase JSONC config.' }
    try { $sourceSettings = $sourceSettingsJson | ConvertFrom-Json -ErrorAction Stop }
    catch { throw "Could not decode parsed source config data: $($_.Exception.Message)" }
    if (-not $sourceSettings.project_id -or $sourceSettings.project_id -cne 'elite-gamma-manager') {
        throw "Unexpected source project_id '$($sourceSettings.project_id)'; refusing to build from an unrecognized project config."
    }
    $currentPorts = @(
        [int]$sourceSettings.shadow, [int]$sourceSettings.api, [int]$sourceSettings.db,
        [int]$sourceSettings.studio, [int]$sourceSettings.smtpWeb, [int]$sourceSettings.smtp,
        [int]$sourceSettings.pop3, [int]$sourceSettings.analytics, [int]$sourceSettings.vector,
        [int]$sourceSettings.pooler, [int]$sourceSettings.inspector
    )
    if ($currentPorts.Count -ne 11 -or ($currentPorts | Sort-Object -Unique).Count -ne 11) {
        throw "Source port inventory is incomplete or contains duplicates: $($currentPorts -join ', ')."
    }

    $dockerInfo = & docker info 2>&1
    if ($LASTEXITCODE -ne 0) { throw "Docker is not running or is unavailable: $dockerInfo" }

    # This snapshot contains migration 1-4 outcomes. The isolated baseline is
    # the snapshot plus only migration 5-10. See AUDIT_STATUS.md for the evidence.
    $baselineMigrationVersions = @(
        '20261125141600', '20261125141718', '20261125141738', '20261125144721'
    )
    $incrementalMigrationVersions = @(
        '20261125192035', '20261126003000', '20261126004000', '20261127175107', '20261128203415', '20261129005952'
    )
    $activeMigrations = @(
        Get-ChildItem -LiteralPath $sourceMigrations -Filter '*.sql' -File |
            Where-Object { $_.Name -notmatch '\.bak$' } |
            Sort-Object Name
    )
    $activeVersions = @($activeMigrations | ForEach-Object { $_.BaseName.Substring(0, 14) })
    if (($activeVersions -join ',') -ne ((@($baselineMigrationVersions + $incrementalMigrationVersions) | Sort-Object) -join ',')) {
        throw "Active migration set differs from the audited 1-10 inventory. Found: $($activeVersions -join ',')"
    }

    foreach ($migration in $activeMigrations) {
        $migrationSql = Get-Content -LiteralPath $migration.FullName -Raw -Encoding utf8
        if ($migrationSql -match '(?im)^\s*DROP\s+(?:TABLE|COLUMN|FUNCTION|POLICY|TRIGGER|INDEX)\b' -or
            $migrationSql -match '(?im)^\s*(?:ALTER\s+[^;]*\bRENAME\b|RENAME\s+(?:COLUMN|TO)\b)') {
            throw "Migration $($migration.Name) contains a destructive or rename operation that this manifest parser cannot safely model. Review and extend the manifest before running."
        }
        $alterStatements = [regex]::Matches($migrationSql, '(?im)^\s*ALTER\s+TABLE\b[^;]*;')
        foreach ($alterMatch in $alterStatements) {
            $alter = ($alterMatch.Value -replace '\s+', ' ').Trim()
            $isKnownColumnAdd = $alter -match '(?i)^ALTER TABLE public\.purchase_items ADD COLUMN cost_status text NOT NULL DEFAULT ''pending_review'';$'
            $isKnownConstraintAdd = $alter -match '(?i)^ALTER TABLE public\.purchase_items ADD CONSTRAINT\b'
            $isKnownNullabilityChange = $alter -match '(?i)^ALTER TABLE public\.sale_items ALTER COLUMN unit_cost_snapshot DROP NOT NULL;$'
            $isKnownRlsEnable = $alter -match '(?i)^ALTER TABLE public\.(inventory_cost_layers|inventory_cost_allocations|inventory_cost_layer_reviews|purchase_expenses) ENABLE ROW LEVEL SECURITY;$'
            if (-not ($isKnownColumnAdd -or $isKnownConstraintAdd -or $isKnownNullabilityChange -or $isKnownRlsEnable)) {
                throw "Migration $($migration.Name) contains an ALTER TABLE statement the final-state manifest cannot model: $alter"
            }
        }
        if ($migrationSql -match '(?im)^\s*ALTER\s+TABLE\b' -and $alterStatements.Count -eq 0) {
            throw "Migration $($migration.Name) contains an ALTER TABLE form the manifest scanner could not parse."
        }
        if ($migrationSql -match '(?im)^\s*ALTER\s+TABLE\b[^;]*\bALTER\s+COLUMN\b' -and
            $migrationSql -notmatch '(?im)^\s*ALTER\s+TABLE\s+public\.sale_items\s+ALTER\s+COLUMN\s+unit_cost_snapshot\s+DROP\s+NOT\s+NULL\s*;') {
            throw "Migration $($migration.Name) changes column type/default/nullability outside the explicit sale_items.unit_cost_snapshot manifest rule."
        }
    }

    $snapshot = Get-Content -LiteralPath $sourceSnapshot -Raw -Encoding utf8
    $baselineIndexMigration = Get-Content -LiteralPath $activeMigrations[0].FullName -Raw -Encoding utf8
    foreach ($indexName in @(
        'cash_movements_business_cash_account_idx', 'payments_business_sale_idx',
        'payments_business_cash_account_idx', 'sales_business_customer_idx',
        'sale_items_business_sale_idx', 'sale_items_business_product_idx',
        'purchases_business_supplier_idx', 'purchase_items_business_product_idx',
        'products_business_brand_idx', 'products_business_category_idx',
        'inventory_count_items_business_product_idx', 'inventory_discrepancies_business_product_idx',
        'stock_movements_business_purchase_idx'
    )) {
        if ($baselineIndexMigration -notmatch "(?is)CREATE\s+INDEX\s+IF\s+NOT\s+EXISTS\s+$indexName\b" -or
            $snapshot -notmatch "(?is)CREATE\s+INDEX\s+`"$indexName`"\s+ON\s+`"public`"\.") {
            throw "Baseline evidence failed: migration 20261125141600 index $indexName is not represented in the snapshot."
        }
        $migrationIndexSignature = Get-IndexSignature $baselineIndexMigration $indexName
        $snapshotIndexSignature = Get-IndexSignature $snapshot $indexName
        if (-not $migrationIndexSignature -or $migrationIndexSignature -cne $snapshotIndexSignature) {
            throw "Baseline index definition differs from migration 20261125141600 for $indexName."
        }
    }

    # The dump's ACL state is authoritative: no SELECT for authenticated/anon
    # on purchase_totals, and no PUBLIC/authenticated execute on the legacy RPC.
    if ($snapshot -match '(?is)GRANT\s+[^;]*\bSELECT\b[^;]*ON\s+TABLE\s+"public"\."purchase_totals"\s+TO\s+"?(authenticated|anon|PUBLIC)"?') {
        throw 'Baseline evidence failed: snapshot grants SELECT on purchase_totals to a restricted client role.'
    }
    if ($snapshot -notmatch '(?is)REVOKE\s+ALL\s+ON\s+FUNCTION\s+"public"\."create_product_with_stock"' -or
        $snapshot -match '(?is)GRANT\s+EXECUTE\s+ON\s+FUNCTION\s+"public"\."create_product_with_stock"[^;]*\s+TO\s+"?authenticated"?') {
        throw 'Baseline evidence failed: snapshot does not encode the migration 20261125141738 RPC restriction.'
    }
    if ($snapshot -notmatch '(?is)CREATE\s+OR\s+REPLACE\s+VIEW\s+"public"\."cash_account_balances"\s+WITH\s*\(\s*"security_invoker"\s*=\s*''true''\s*\)' -or
        $snapshot -notmatch '(?is)CREATE\s+OR\s+REPLACE\s+VIEW\s+"public"\."cash_account_balances".*?"public"\."cash_accounts".*?"public"\."cash_movements"') {
        throw 'Baseline evidence failed: snapshot is missing the RLS-safe cash_account_balances view from migration 20261125144721.'
    }

    # Explicitly prove that post-baseline schema is not already in the snapshot.
    foreach ($postBaselineObject in @(
        'inventory_cost_layers', 'inventory_cost_allocations', 'inventory_cost_layer_reviews',
        'purchase_expenses', 'inventory_fifo_product_balances', 'inventory_fifo_sale_costs',
        'inventory_fifo_return_cogs'
    )) {
        if ($snapshot -match "(?i)(CREATE\s+TABLE(?:\s+IF\s+NOT\s+EXISTS)?|CREATE\s+(?:OR\s+REPLACE\s+)?VIEW)\s+(?:`"public`"\.)?`"?$postBaselineObject`"?\b") {
            throw "Baseline overlap found: post-baseline object $postBaselineObject already exists in the snapshot. Refusing to replay migrations."
        }
    }
    $purchaseItemsBaseline = [regex]::Match($snapshot, '(?is)CREATE\s+TABLE\s+IF\s+NOT\s+EXISTS\s+"public"\."purchase_items"\s*\((?<body>.*?)\n\);')
    $saleItemsBaseline = [regex]::Match($snapshot, '(?is)CREATE\s+TABLE\s+IF\s+NOT\s+EXISTS\s+"public"\."sale_items"\s*\((?<body>.*?)\n\);')
    if (-not $purchaseItemsBaseline.Success -or $purchaseItemsBaseline.Groups['body'].Value -match '(?im)^\s*"cost_status"\s+' -or
        -not $saleItemsBaseline.Success -or $saleItemsBaseline.Groups['body'].Value -notmatch '(?im)^\s*"unit_cost_snapshot"\s+[^\r\n]*\bNOT\s+NULL\b') {
        throw 'The FIFO snapshot boundary is ambiguous: purchase_items.cost_status must be absent and sale_items.unit_cost_snapshot must still be NOT NULL.'
    }
    if ($snapshot -match '(?is)CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+(?:"public"\.|public\.)"?add_purchase_item_with_cost_status"?\s*\(') {
        throw 'The snapshot already contains add_purchase_item_with_cost_status; the audited migration boundary would be invalid.'
    }

    $projectSuffix = [Guid]::NewGuid().ToString('N').Substring(0, 8)
    $script:ProjectId = $projectSuffix
    $script:TempRoot = Join-Path ([IO.Path]::GetTempPath()) "elite-gamma-rebuild-$projectSuffix"
    $tempSupabase = Join-Path $script:TempRoot 'supabase'
    $tempMigrations = Join-Path $tempSupabase 'migrations'
    $tempTests = Join-Path $tempSupabase 'tests'
    $tempConfig = Join-Path $tempSupabase 'config.jsonc'

    if ($script:ProjectId -cnotmatch '^[0-9a-f]{8}$' -or $script:ProjectId -ceq 'elite-gamma-manager') {
        throw "Generated project_id is not the exact short UUID or collides with the repository project: $script:ProjectId"
    }
    if (Test-Path -LiteralPath $script:TempRoot) { throw "Temporary directory already exists: $script:TempRoot" }
    New-Item -ItemType Directory -Path $tempMigrations -Force | Out-Null
    New-Item -ItemType Directory -Path $tempTests -Force | Out-Null

    # Source JSONC parsing and all dependencies were checked before this temp directory.
    $basePort = 0
    $tempPorts = $null
    for ($attempt = 0; $attempt -lt 100 -and -not $tempPorts; $attempt++) {
        $candidate = Get-Random -Minimum 56000 -Maximum 58000
        $candidatePorts = @(
            ($candidate - 1), $candidate, ($candidate + 1), ($candidate + 2),
            ($candidate + 3), ($candidate + 4), ($candidate + 5), ($candidate + 6),
            ($candidate + 7), ($candidate + 8), ($candidate + 9)
        )
        if (@($candidatePorts | Where-Object { $_ -in $currentPorts }).Count -gt 0) { continue }
        $portsAvailable = $true
        foreach ($port in $candidatePorts) {
            $listener = [System.Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, $port)
            try { $listener.Start() } catch { $portsAvailable = $false } finally { $listener.Stop() }
            if (-not $portsAvailable) { break }
        }
        if ($portsAvailable) { $tempPorts = $candidatePorts }
    }
    if (-not $tempPorts) { throw 'Could not find eleven free ports disjoint from the current project port set.' }
    $basePort = $tempPorts[1]

    $writeConfigScript = @'
const fs = require('node:fs');
const JSON5 = require(require.resolve(process.argv[5]));
const source = JSON5.parse(fs.readFileSync(process.argv[1], 'utf8'));
const destination = process.argv[2];
const id = process.argv[3];
const base = Number(process.argv[4]);
source.project_id = id;
source.api.port = base;
source.db.shadow_port = base - 1;
source.db.port = base + 1;
source.studio.port = base + 2;
source.local_smtp.port = base + 3;
source.local_smtp.smtp_port = base + 4;
source.local_smtp.pop3_port = base + 5;
source.analytics.port = base + 6;
source.analytics.vector_port = base + 7;
source.db.pooler.port = base + 8;
source.edge_runtime.inspector_port = base + 9;
fs.writeFileSync(destination, JSON.stringify(source, null, 2) + '\n', { encoding: 'utf8', flag: 'wx' });
'@
    & $nodeCommand.Source -e $writeConfigScript $sourceConfig $tempConfig $script:ProjectId $basePort $json5Package
    if ($LASTEXITCODE -ne 0) { throw 'Could not create the temporary Supabase config.' }

    $validatedConfigJson = & $nodeCommand.Source -e $sourceSettingsScript $tempConfig $json5Package
    if ($LASTEXITCODE -ne 0) { throw 'Temporary config JSON/JSONC parsing failed.' }
    $validatedConfig = $validatedConfigJson | ConvertFrom-Json
    if ($validatedConfig.project_id -cne $script:ProjectId) {
        throw "Temporary config project_id mismatch. Expected '$script:ProjectId', found '$($validatedConfig.project_id)'."
    }
    $configuredPorts = @(
        [int]$validatedConfig.shadow, [int]$validatedConfig.api, [int]$validatedConfig.db,
        [int]$validatedConfig.studio, [int]$validatedConfig.smtpWeb, [int]$validatedConfig.smtp,
        [int]$validatedConfig.pop3, [int]$validatedConfig.analytics, [int]$validatedConfig.vector,
        [int]$validatedConfig.pooler, [int]$validatedConfig.inspector
    )
    if (($configuredPorts | Sort-Object -Unique).Count -ne 11 -or
        @($configuredPorts | Where-Object { $_ -in $currentPorts }).Count -gt 0 -or
        (@($configuredPorts | Sort-Object) -join ',') -ne (@($tempPorts | Sort-Object) -join ',')) {
        throw 'Temporary port validation failed or a port collides with the current project.'
    }

    # This official local-only CLI command validates syntax, known keys, and
    # values without starting services or contacting Supabase APIs.
    & $script:SupabaseCli config validate --workdir $script:TempRoot
    if ($LASTEXITCODE -ne 0) { throw 'Supabase CLI rejected the temporary project configuration.' }

    # Recheck immediately before start to reduce bind races after the probe.
    foreach ($port in $configuredPorts) {
        $listener = [System.Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, $port)
        try { $listener.Start() } catch { throw "Temporary port $port became unavailable before start." } finally { $listener.Stop() }
    }

    Write-Host "Isolated project_id: $script:ProjectId"
    Write-Host "Isolated directory: $script:TempRoot"
    Write-Host "Configured ports (shadow, API, DB, Studio UI, SMTP UI, SMTP, POP3, analytics, vector, pooler, inspector): $($configuredPorts -join ', ')"
    Write-Host "If inspection is needed, stop only this project with: `"$script:SupabaseCli`" stop --workdir `"$script:TempRoot`""
    Write-Host 'Starting the isolated project. The current project is never stopped or reset.'

    & $script:SupabaseCli start --workdir $script:TempRoot
    if ($LASTEXITCODE -ne 0) { throw 'Supabase start failed.' }

    # Identify the Postgres container by Supabase CLI ownership labels, then
    # require the exact generated container name and verify all identity labels.
    if ($script:ProjectId -ceq 'elite-gamma-manager') {
        throw 'Refusing to select a container for the original project elite-gamma-manager.'
    }
    $containerIds = @(& docker ps -aq `
        --filter "label=com.supabase.cli.project=$($script:ProjectId)" `
        --filter "label=com.supabase.cli.workdir=$($script:TempRoot)")
    if ($LASTEXITCODE -ne 0) { throw 'Could not query Docker containers by exact Supabase CLI project/workdir labels.' }
    $containerIds = @($containerIds | ForEach-Object { ([string]$_).Trim() } | Where-Object { $_ -match '^[0-9a-f]{12,64}$' } | Select-Object -Unique)

    $containerCandidates = @(
        foreach ($candidateId in $containerIds) {
            $inspectionJson = & docker inspect --format '{{json .}}' $candidateId
            if ($LASTEXITCODE -ne 0) {
                throw "Could not inspect candidate container $candidateId; refusing snapshot copy."
            }
            try { $inspection = $inspectionJson | ConvertFrom-Json -ErrorAction Stop }
            catch { throw "Docker returned invalid inspection JSON for candidate ${candidateId}: $($_.Exception.Message)" }
            $candidateName = ([string]$inspection.Name).TrimStart('/')
            [pscustomobject]@{
                Id = $candidateId
                Name = $candidateName
                Labels = $inspection.Config.Labels
                Image = [string]$inspection.Config.Image
            }
        }
    )

    $expectedContainerName = "supabase_db_$($script:ProjectId)"
    $matchingContainers = @(
        $containerCandidates | Where-Object {
            $_.Name -ceq $expectedContainerName -and
            $_.Labels.'com.supabase.cli.project' -ceq $script:ProjectId -and
            $_.Labels.'com.supabase.cli.workdir' -ceq $script:TempRoot -and
            $_.Labels.'com.docker.compose.project' -ceq $script:ProjectId -and
            $_.Image -match '(?i)postgres'
        }
    )
    if ($matchingContainers.Count -ne 1) {
        $candidateSummary = if ($containerCandidates.Count -eq 0) {
            '  (no containers returned by the exact Supabase CLI label filters)'
        } else {
            ($containerCandidates | ForEach-Object {
                $labelText = if ($_.Labels) { $_.Labels | ConvertTo-Json -Compress -Depth 8 } else { '{}' }
                "  name=$($_.Name); id=$($_.Id); labels=$labelText"
            }) -join [Environment]::NewLine
        }
        throw "Expected exactly one PostgreSQL container named '$expectedContainerName' with exact temporary project/workdir labels; found $($matchingContainers.Count). Candidates:`n$candidateSummary"
    }
    $databaseContainer = $matchingContainers[0].Id

    $snapshotCopy = Join-Path $tempSupabase 'candidate_baseline.sql'
    Copy-Item -LiteralPath $sourceSnapshot -Destination $snapshotCopy
    $sourceSnapshotHash = (Get-FileHash -LiteralPath $sourceSnapshot -Algorithm SHA256).Hash
    $copiedSnapshotHash = (Get-FileHash -LiteralPath $snapshotCopy -Algorithm SHA256).Hash
    if ($sourceSnapshotHash -cne $copiedSnapshotHash) { throw 'Snapshot copy integrity check failed.' }

    $containerSnapshot = '/tmp/elite-gamma-candidate-baseline.sql'
    & docker cp $snapshotCopy "${databaseContainer}:$containerSnapshot"
    if ($LASTEXITCODE -ne 0) { throw 'Could not copy the verified snapshot into the isolated Postgres container.' }
    & docker exec $databaseContainer psql -U postgres -d postgres -v ON_ERROR_STOP=1 -f $containerSnapshot
    if ($LASTEXITCODE -ne 0) { throw 'Snapshot failed to load into the isolated database.' }

    $incrementalFiles = @($activeMigrations | Where-Object { $_.BaseName.Substring(0, 14) -in $incrementalMigrationVersions })
    if ($incrementalFiles.Count -ne $incrementalMigrationVersions.Count) {
        throw 'The set of post-baseline migrations is incomplete; refusing to proceed.'
    }
    foreach ($migration in $incrementalFiles) {
        Copy-Item -LiteralPath $migration.FullName -Destination $tempMigrations
        $sourceHash = (Get-FileHash -LiteralPath $migration.FullName -Algorithm SHA256).Hash
        $copyHash = (Get-FileHash -LiteralPath (Join-Path $tempMigrations $migration.Name) -Algorithm SHA256).Hash
        if ($sourceHash -cne $copyHash) { throw "Migration copy integrity check failed for $($migration.Name)." }
    }
    Get-ChildItem -LiteralPath $sourceTests -Filter '*.test.sql' -File |
        ForEach-Object { Copy-Item -LiteralPath $_.FullName -Destination $tempTests }

    Write-Host 'Applying only post-baseline migrations with Supabase CLI, in normal version order.'
    & $script:SupabaseCli migration up --workdir $script:TempRoot
    if ($LASTEXITCODE -ne 0) { throw 'A post-baseline migration failed.' }

    # The recovery snapshot contains the GRANTs for this view but omits the
    # migration's REVOKE. Reapply that exact ACL section after migrations so
    # Supabase's local default grants cannot leave anon/PUBLIC access behind.
    # The target is the already-verified temporary Postgres container only.
    $cashBalanceAclStatements = @(
        'REVOKE ALL ON TABLE public.cash_account_balances FROM PUBLIC, anon, authenticated;',
        'GRANT SELECT ON TABLE public.cash_account_balances TO authenticated, service_role;'
    )
    foreach ($aclStatement in $cashBalanceAclStatements) {
        & docker exec $databaseContainer psql -U postgres -d postgres -v ON_ERROR_STOP=1 -c $aclStatement
        if ($LASTEXITCODE -ne 0) { throw "Could not apply the audited cash_account_balances ACL in the isolated database: $aclStatement" }
    }

    # Full source-derived name inventory (tables/columns/constraints/indexes/
    # views/triggers/policies/functions) is built below; the SQL checks catalog
    # definitions and security predicates rather than relying on object counts.
    $tableColumnMap = [ordered]@{}
    $columnSpecs = [ordered]@{}
    $tablePattern = '(?is)CREATE\s+TABLE\s+IF\s+NOT\s+EXISTS\s+"public"\."(?<table>[^"]+)"\s*\((?<body>.*?)\n\);'
    foreach ($match in [regex]::Matches($snapshot, $tablePattern)) {
        $tableName = $match.Groups['table'].Value
        if (-not $tableColumnMap.Contains($tableName)) { $tableColumnMap[$tableName] = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal) }
        foreach ($line in ($match.Groups['body'].Value -split "`r?`n")) {
            $column = [regex]::Match($line, '^\s*"(?<column>[^"]+)"\s+(?<declaration>.+?)\s*,?\s*$')
            if ($column.Success) {
                $columnName = $column.Groups['column'].Value
                $columnSpecs["$tableName|$columnName"] = Convert-SqlColumnDeclaration $column.Groups['declaration'].Value
                [void]$tableColumnMap[$tableName].Add($columnName)
            }
        }
    }
    foreach ($migration in $incrementalFiles) {
        $sql = Get-Content -LiteralPath $migration.FullName -Raw -Encoding utf8
        foreach ($match in [regex]::Matches($sql, '(?is)CREATE\s+TABLE\s+public\.(?<table>[a-z_][a-z0-9_]*)\s*\((?<body>.*?)\n\);')) {
            $tableName = $match.Groups['table'].Value
            if (-not $tableColumnMap.Contains($tableName)) { $tableColumnMap[$tableName] = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal) }
            foreach ($line in ($match.Groups['body'].Value -split "`r?`n")) {
                # Migration CREATE TABLE declarations use two-space indentation;
                # deeper lines belong to multiline CHECK/constraint expressions.
                $column = [regex]::Match($line, '^ {2,4}(?<column>[a-z_][a-z0-9_]*)\s+(?<declaration>.+?)\s*,?\s*$')
                if ($column.Success -and $column.Groups['column'].Value -notmatch '^(?i)(CONSTRAINT|PRIMARY|UNIQUE|CHECK|FOREIGN)$') {
                    $columnName = $column.Groups['column'].Value
                    $columnSpecs["$tableName|$columnName"] = Convert-SqlColumnDeclaration $column.Groups['declaration'].Value
                    [void]$tableColumnMap[$tableName].Add($columnName)
                }
            }
        }
        foreach ($match in [regex]::Matches($sql, '(?im)^ALTER\s+TABLE\s+public\.(?<table>[a-z_][a-z0-9_]*)\s+ADD\s+COLUMN(?:\s+IF\s+NOT\s+EXISTS)?\s+(?<column>[a-z_][a-z0-9_]*)\s+(?<declaration>[^;\r\n]+)')) {
            $tableName = $match.Groups['table'].Value
            if (-not $tableColumnMap.Contains($tableName)) { throw "Column addition references unknown baseline table $tableName." }
            $columnName = $match.Groups['column'].Value
            if ($columnSpecs.Contains("$tableName|$columnName")) { throw "Migration attempts to duplicate column $tableName.$columnName in the source-derived manifest." }
            $columnSpecs["$tableName|$columnName"] = Convert-SqlColumnDeclaration $match.Groups['declaration'].Value
            [void]$tableColumnMap[$tableName].Add($columnName)
        }
    }
    $saleCostSnapshotKey = 'sale_items|unit_cost_snapshot'
    if (-not $columnSpecs.Contains($saleCostSnapshotKey)) { throw 'The source column manifest is missing sale_items.unit_cost_snapshot.' }
    $columnSpecs[$saleCostSnapshotKey].Nullable = $true
    if ($columnSpecs.Count -ne ($tableColumnMap.Values | ForEach-Object { $_.Count } | Measure-Object -Sum).Sum) {
        throw 'The source-derived column attribute manifest is incomplete; aborting rather than checking names only.'
    }
    if ($tableColumnMap.Count -ne 30) { throw "Source-derived table manifest expected 30 public tables; parsed $($tableColumnMap.Count). Refusing weak validation." }

    $constraintNames = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $indexNames = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $viewNames = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $functionNames = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $functionArities = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $functionSignatures = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $functionParameterNames = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $triggerNames = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $triggerManifest = [System.Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    $policyNames = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
    $policyManifest = [System.Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
    $sourceSqlFiles = @($sourceSnapshot) + @($activeMigrations | ForEach-Object { $_.FullName })
    foreach ($sqlPath in $sourceSqlFiles) {
        $sqlSource = Get-Content -LiteralPath $sqlPath -Raw -Encoding utf8
        foreach ($m in [regex]::Matches($sqlSource, '(?im)\b(?:ADD\s+)?CONSTRAINT\s+"?(?<name>[a-z_][a-z0-9_]*)"?')) { [void]$constraintNames.Add($m.Groups['name'].Value) }
        foreach ($m in [regex]::Matches($sqlSource, '(?im)CREATE\s+(?:UNIQUE\s+)?INDEX\s+(?:IF\s+NOT\s+EXISTS\s+)?"?(?<name>[a-z_][a-z0-9_]*)"?')) { [void]$indexNames.Add($m.Groups['name'].Value) }
        foreach ($m in [regex]::Matches($sqlSource, '(?im)CREATE\s+(?:OR\s+REPLACE\s+)?VIEW\s+(?:"public"\.|public\.)?"?(?<name>[a-z_][a-z0-9_]*)"?')) { [void]$viewNames.Add($m.Groups['name'].Value) }
        foreach ($m in [regex]::Matches($sqlSource, '(?im)CREATE\s+(?:OR\s+REPLACE\s+)?FUNCTION\s+(?:"public"\.|public\.)?"?(?<name>[a-z_][a-z0-9_]*)"?\s*\(')) {
            $functionName = $m.Groups['name'].Value
            $openParen = $m.Index + $m.Length - 1
            $argumentListJson = Get-FunctionArgumentList $sqlSource $openParen
            # Keep ConvertFrom-Json's argument array intact. Piping JSON arrays
            # through ConvertFrom-Json in Windows PowerShell 5.1 can enumerate
            # them as one pipeline object; stringifying that object joined
            # parameter names and types into an invalid regprocedure identity.
            $parsedArguments = ConvertFrom-Json -InputObject $argumentListJson
            $argumentList = @($parsedArguments)
            $argumentTypes = [System.Collections.Generic.List[string]]::new()
            $parameterNames = [System.Collections.Generic.List[string]]::new()
            foreach ($functionArgument in $argumentList) {
                $argumentParts = Split-FunctionArgumentDeclaration ([string]$functionArgument)
                [void]$parameterNames.Add($argumentParts.Name)
                # PostgreSQL function identity excludes pure OUT arguments;
                # IN, INOUT and VARIADIC arguments participate in regprocedure.
                if ($argumentParts.Mode -ne 'OUT') {
                    [void]$argumentTypes.Add((Convert-FunctionArgumentToType ([string]$functionArgument)))
                }
            }
            $argumentCount = $argumentTypes.Count
            [void]$functionNames.Add($functionName)
            [void]$functionArities.Add("$functionName|$argumentCount")
            $functionIdentity = "public.$functionName($([string]::Join(',', $argumentTypes.ToArray())))"
            [void]$functionSignatures.Add($functionIdentity)
            for ($parameterIndex = 0; $parameterIndex -lt $parameterNames.Count; $parameterIndex++) {
                if ($parameterNames[$parameterIndex]) {
                    [void]$functionParameterNames.Add(($functionIdentity + '|' + ($parameterIndex + 1) + '|' + $parameterNames[$parameterIndex]))
                }
            }
        }
        foreach ($m in [regex]::Matches($sqlSource, '(?is)CREATE\s+(?:OR\s+REPLACE\s+)?TRIGGER\s+"?(?<name>[a-z_][a-z0-9_]*)"?\s+(?<timing>.*?)\s+ON\s+(?:"public"\.|public\.)?"?(?<table>[a-z_][a-z0-9_]*)"?.*?EXECUTE\s+(?:FUNCTION|PROCEDURE)\s+(?:"public"\.|public\.)?"?(?<function>[a-z_][a-z0-9_]*)"?')) {
            $triggerName = $m.Groups['name'].Value
            $tableName = $m.Groups['table'].Value
            $triggerKey = "$tableName|$triggerName"
            $triggerTiming = $m.Groups['timing'].Value
            $triggerDefinitionSource = $sqlSource.Substring($m.Index, $m.Length)
            $triggerType = 0
            if ($triggerTiming -match '(?i)\bBEFORE\b') { $triggerType += 2 }
            elseif ($triggerTiming -match '(?i)\bINSTEAD\s+OF\b') { $triggerType += 64 }
            if ($triggerTiming -match '(?i)\bINSERT\b') { $triggerType += 4 }
            if ($triggerTiming -match '(?i)\bDELETE\b') { $triggerType += 8 }
            if ($triggerTiming -match '(?i)\bUPDATE\b') { $triggerType += 16 }
            if ($triggerTiming -match '(?i)\bTRUNCATE\b') { $triggerType += 32 }
            if ($triggerDefinitionSource -match '(?i)\bFOR\s+EACH\s+ROW\b') { $triggerType += 1 }
            elseif ($triggerDefinitionSource -notmatch '(?i)\bFOR\s+EACH\s+STATEMENT\b') { throw "Trigger $triggerKey has no representable row/statement scope." }
            if ($triggerType -eq 0) { throw "Trigger $triggerKey has no representable timing/events." }
            $triggerManifest[$triggerKey] = [pscustomobject]@{
                Name = $triggerName
                Table = $tableName
                Function = $m.Groups['function'].Value
                Timing = if ($triggerTiming.TrimStart() -match '^(?i)(BEFORE|AFTER|INSTEAD OF)') { $Matches[1].ToUpperInvariant() } else { throw "Trigger $triggerKey has unsupported timing." }
                Type = $triggerType
            }
            [void]$triggerNames.Add($triggerName)
        }
        foreach ($m in [regex]::Matches($sqlSource, '(?is)CREATE\s+POLICY\s+"?(?<name>[a-z_][a-z0-9_]*)"?\s+ON\s+(?:"public"\.|public\.)"?(?<table>[a-z_][a-z0-9_]*)"?(?<body>.*?);')) {
            $policyName = $m.Groups['name'].Value
            $policyTable = $m.Groups['table'].Value
            $policyBody = $m.Groups['body'].Value
            $commandMatch = [regex]::Match($policyBody, '(?i)\bFOR\s+(?<command>SELECT|INSERT|UPDATE|DELETE|ALL)\b')
            $policyCommand = if ($commandMatch.Success) { $commandMatch.Groups['command'].Value.ToUpperInvariant() } else { 'ALL' }
            $roleMatch = [regex]::Match($policyBody, '(?is)\bTO\s+(?<roles>.*?)(?=\s+(?:USING|WITH\s+CHECK)\b|$)')
            $policyRoles = if ($roleMatch.Success) {
                @($roleMatch.Groups['roles'].Value.Split(',') | ForEach-Object { $_.Trim().Trim('"').ToLowerInvariant() })
            } else { @('public') }
            if (@($policyRoles | Where-Object { $_ -notmatch '^[a-z_][a-z0-9_]*$' }).Count -gt 0) {
                throw "Policy $policyTable.$policyName has a role clause the manifest parser cannot represent."
            }
            $policyKey = "$policyTable|$policyName"
            $policyManifest[$policyKey] = [pscustomobject]@{
                Name = $policyName
                Table = $policyTable
                Command = $policyCommand
                Roles = @($policyRoles | Sort-Object -Unique)
                HasUsing = [regex]::IsMatch($policyBody, '(?is)\bUSING\s*\(')
                HasCheck = [regex]::IsMatch($policyBody, '(?is)\bWITH\s+CHECK\s*\(')
                RequiresOwns = $policyBody -match '(?i)owns_business'
                RequiresUid = $policyBody -match '(?i)auth\s*\.\s*uid|"auth"\s*\.\s*"uid"'
                RequiresOwner = $policyBody -match '(?i)owner_id'
            }
            [void]$policyNames.Add($policyName)
        }
    }
    if ($constraintNames.Count -lt 50 -or $indexNames.Count -lt 35 -or $viewNames.Count -ne 7 -or $functionNames.Count -lt 40 -or $triggerManifest.Count -lt 10 -or $policyNames.Count -lt 40) {
        throw "Source object manifest looks incomplete (constraints=$($constraintNames.Count), indexes=$($indexNames.Count), views=$($viewNames.Count), functions=$($functionNames.Count), triggers=$($triggerNames.Count), policies=$($policyNames.Count))."
    }

    $tableValues = ($tableColumnMap.Keys | Sort-Object | ForEach-Object { '(' + (Quote-SqlLiteral $_) + ')' }) -join ",`n  "
    $columnValues = foreach ($columnKey in ($columnSpecs.Keys | Sort-Object)) {
        $parts = $columnKey -split '\|', 2
        $tableName = $parts[0]
        $columnName = $parts[1]
        $spec = $columnSpecs[$columnKey]
        $identityGeneration = if ($spec.IdentityGeneration) { Quote-SqlLiteral $spec.IdentityGeneration } else { 'NULL' }
        # information_schema exposes these modifiers as cardinal_number (integer).
        # Explicitly type NULL rows so VALUES cannot infer text for all-NULL columns.
        $charMaxSql = ConvertTo-SqlIntegerLiteral $spec.CharacterMaximumLength
        $numericPrecisionSql = ConvertTo-SqlIntegerLiteral $spec.NumericPrecision
        $numericScaleSql = ConvertTo-SqlIntegerLiteral $spec.NumericScale
        $dateTimePrecisionSql = ConvertTo-SqlIntegerLiteral $spec.DateTimePrecision
        $nullableSql = if ($spec.Nullable) { "'YES'" } else { "'NO'" }
        $generatedSql = if ($spec.IsGenerated) { "'ALWAYS'" } else { "'NEVER'" }
        $defaultMarkersSql = if ($spec.DefaultMarkerKind -eq 'none') {
            'NULL, NULL'
        } else {
            (Quote-SqlLiteral $spec.DefaultMarkerKind) + ', ' + (Quote-SqlLiteral $spec.DefaultMarker)
        }
        $generationExpressionSql = if ($spec.GenerationExpression) { Quote-SqlLiteral $spec.GenerationExpression } else { "''" }
        '(' + (Quote-SqlLiteral $tableName) + ', ' + (Quote-SqlLiteral $columnName) + ', ' + (Quote-SqlLiteral $spec.DataType) + ', ' + (Quote-SqlLiteral $spec.UdtName) + ', ' +
          $charMaxSql + ', ' + $numericPrecisionSql + ', ' + $numericScaleSql + ', ' + $dateTimePrecisionSql + ', ' +
          $nullableSql + ', ' + ([string]$spec.HasDefault).ToLowerInvariant() + ', ' + ([string]$spec.IsIdentity).ToLowerInvariant() + ', ' + $identityGeneration + ', ' +
          $generatedSql + ', ' + ([string]$spec.HasGenerationExpression).ToLowerInvariant() + ', ' + $defaultMarkersSql + ', ' +
          $generationExpressionSql + ')'
    }
    $columnValues = $columnValues -join ",`n  "
    $constraintValues = ($constraintNames | Sort-Object | ForEach-Object { '(' + (Quote-SqlLiteral $_) + ')' }) -join ",`n  "
    $indexValues = ($indexNames | Sort-Object | ForEach-Object { '(' + (Quote-SqlLiteral $_) + ')' }) -join ",`n  "
    $viewValues = ($viewNames | Sort-Object | ForEach-Object { '(' + (Quote-SqlLiteral $_) + ')' }) -join ",`n  "
    $functionValues = ($functionNames | Sort-Object | ForEach-Object { '(' + (Quote-SqlLiteral $_) + ')' }) -join ",`n  "
    $functionArityValues = ($functionArities | Sort-Object | ForEach-Object {
        $parts = $_ -split '\|', 2
        '(' + (Quote-SqlLiteral $parts[0]) + ', ' + [int]$parts[1] + ')'
    }) -join ",`n  "
    $functionSignatureValues = ($functionSignatures | Sort-Object | ForEach-Object { '(' + (Quote-SqlLiteral $_) + ')' }) -join ",`n  "
    $functionParameterValues = ($functionParameterNames | Sort-Object | ForEach-Object {
        $parts = $_ -split '\|', 3
        '(' + (Quote-SqlLiteral $parts[0]) + ', ' + [int]$parts[1] + ', ' + (Quote-SqlLiteral $parts[2]) + ')'
    }) -join ",`n  "
    $triggerValues = ($triggerManifest.Values | Sort-Object Table,Name | ForEach-Object {
        '(' + (Quote-SqlLiteral $_.Name) + ', ' + (Quote-SqlLiteral $_.Table) + ', ' + (Quote-SqlLiteral $_.Function) + ', ' + (Quote-SqlLiteral $_.Timing) + ', ' + [int]$_.Type + ')'
    }) -join ",`n  "
    $policyValues = ($policyManifest.Values | Sort-Object Table,Name | ForEach-Object {
        $roleArray = 'ARRAY[' + (($_.Roles | ForEach-Object { Quote-SqlLiteral $_ }) -join ',') + ']::name[]'
        '(' + (Quote-SqlLiteral $_.Table) + ', ' + (Quote-SqlLiteral $_.Name) + ', ' + (Quote-SqlLiteral $_.Command) + ', ' + $roleArray + ', ' +
          ([string]$_.HasUsing).ToLowerInvariant() + ', ' + ([string]$_.HasCheck).ToLowerInvariant() + ', ' +
          ([string]$_.RequiresOwns).ToLowerInvariant() + ', ' + ([string]$_.RequiresUid).ToLowerInvariant() + ', ' + ([string]$_.RequiresOwner).ToLowerInvariant() + ')'
    }) -join ",`n  "

    $structureQuery = @"
WITH expected_tables(name) AS (VALUES
  $tableValues
), expected_columns(table_name, column_name, data_type, udt_name, character_maximum_length, numeric_precision, numeric_scale, datetime_precision, is_nullable, has_default, is_identity, identity_generation, is_generated, has_generation_expression, default_marker_kind, default_marker, generation_expression) AS (VALUES
  $columnValues
), expected_constraints(name) AS (VALUES
  $constraintValues
), expected_indexes(name) AS (VALUES
  $indexValues
), expected_views(name) AS (VALUES
  $viewValues
), expected_function_names(name) AS (VALUES
  $functionValues
), expected_function_arities(name, argument_count) AS (VALUES
  $functionArityValues
), expected_function_signatures(signature) AS (VALUES
  $functionSignatureValues
), expected_function_parameters(signature, parameter_position, parameter_name) AS (VALUES
  $functionParameterValues
), expected_triggers(name, table_name, function_name, timing, trigger_type) AS (VALUES
  $triggerValues
), expected_policy_specs(table_name, name, command, roles, has_using, has_check, requires_owns, requires_uid, requires_owner) AS (VALUES
  $policyValues
), expected_core_functions(signature) AS (VALUES
  ('public.process_inventory_fifo_movement(uuid,boolean)'),
  ('public.process_inventory_fifo_trigger()'),
  ('public.review_inventory_cost_layer(uuid,uuid,numeric,text,text)'),
  ('public.add_purchase_item_with_cost_status(uuid,uuid,uuid,integer,numeric,text)'),
  ('public.add_sale_item(uuid,uuid,uuid,integer,numeric)'),
  ('public.confirm_sale_payment(uuid,uuid,uuid)'),
  ('public.register_sale_return(uuid,uuid,uuid,uuid,integer,text)'),
  ('public.receive_purchase(uuid,uuid)'),
  ('public.receive_purchase_stock()'),
  ('public.guard_purchase_expense_draft()'),
  ('public.guard_product_cost_review()'),
  ('public.review_product_catalog_cost(uuid,uuid,text,text)')
), required_view_definitions(name, body_fragment) AS (VALUES
  ('cash_account_balances','cash_movements'),
  ('inventory_fifo_product_balances','inventory_cost_layers'),
    ('inventory_fifo_return_cogs','origin_sale_item_id'),
  ('inventory_fifo_sale_costs','inventory_cost_allocations'),
  ('product_stock','stock_movements'),
  ('purchase_financial_summary','landed_total_pen'),
  ('purchase_totals','purchases')
), required_fk_targets(name, source_columns, referenced_schema, referenced_table, target_columns) AS (VALUES
  ('inventory_cost_layers_business_product_fkey',ARRAY['business_id','product_id']::text[],'public','products',ARRAY['business_id','id']::text[]),
  ('inventory_cost_layers_source_movement_id_fkey',ARRAY['source_movement_id']::text[],'public','stock_movements',ARRAY['id']::text[]),
  ('inventory_cost_layers_origin_sale_item_id_fkey',ARRAY['origin_sale_item_id']::text[],'public','sale_items',ARRAY['id']::text[]),
  ('inventory_cost_layers_origin_sale_layer_id_fkey',ARRAY['origin_sale_layer_id']::text[],'public','inventory_cost_layers',ARRAY['id']::text[]),
  ('inventory_cost_allocations_business_product_fkey',ARRAY['business_id','product_id']::text[],'public','products',ARRAY['business_id','id']::text[]),
  ('inventory_cost_allocations_stock_movement_id_fkey',ARRAY['stock_movement_id']::text[],'public','stock_movements',ARRAY['id']::text[]),
  ('inventory_cost_allocations_inventory_cost_layer_id_fkey',ARRAY['inventory_cost_layer_id']::text[],'public','inventory_cost_layers',ARRAY['id']::text[]),
  ('inventory_cost_allocations_sale_item_id_fkey',ARRAY['sale_item_id']::text[],'public','sale_items',ARRAY['id']::text[]),
  ('inventory_cost_layer_reviews_inventory_cost_layer_id_fkey',ARRAY['inventory_cost_layer_id']::text[],'public','inventory_cost_layers',ARRAY['id']::text[]),
  ('inventory_cost_layer_reviews_reviewed_by_fkey',ARRAY['reviewed_by']::text[],'auth','users',ARRAY['id']::text[]),
  ('inventory_cost_layer_reviews_business_layer_fkey',ARRAY['business_id','inventory_cost_layer_id']::text[],'public','inventory_cost_layers',ARRAY['business_id','id']::text[]),
  ('product_cost_reviews_business_product_fk',ARRAY['business_id','product_id']::text[],'public','products',ARRAY['business_id','id']::text[]),
  ('product_cost_reviews_reviewed_by_fkey',ARRAY['reviewed_by']::text[],'auth','users',ARRAY['id']::text[]),
  ('purchase_expenses_purchase_fk',ARRAY['business_id','purchase_id']::text[],'public','purchases',ARRAY['business_id','id']::text[])
), core_function_bodies(signature, body_fragment) AS (VALUES
  ('public.process_inventory_fifo_movement(uuid,boolean)','inventory_cost_allocations'),
  ('public.process_inventory_fifo_trigger()','process_inventory_fifo_movement'),
  ('public.review_inventory_cost_layer(uuid,uuid,numeric,text,text)','inventory_cost_layer_reviews'),
  ('public.add_purchase_item_with_cost_status(uuid,uuid,uuid,integer,numeric,text)','p_cost_status is null'),
  ('public.add_sale_item(uuid,uuid,uuid,integer,numeric)','sale_items'),
  ('public.confirm_sale_payment(uuid,uuid,uuid)','stock_movements'),
  ('public.register_sale_return(uuid,uuid,uuid,uuid,integer,text)','sale-return:'),
  ('public.receive_purchase(uuid,uuid)','purchase_expenses'),
  ('public.receive_purchase_stock()','stock_movements'),
  ('public.guard_purchase_expense_draft()','for update'),
  ('public.guard_product_cost_review()','app.product_cost_review_id'),
  ('public.review_product_catalog_cost(uuid,uuid,text,text)','p_evidence_source is null')
), expected_columns_check AS (
  SELECT e.table_name, e.column_name
  FROM expected_columns e
  LEFT JOIN information_schema.columns c
    ON c.table_schema = 'public' AND c.table_name = e.table_name AND c.column_name = e.column_name
  WHERE c.column_name IS NULL
     OR c.data_type <> e.data_type
     OR c.udt_name <> e.udt_name
     OR (e.character_maximum_length IS NOT NULL AND c.character_maximum_length::integer IS DISTINCT FROM e.character_maximum_length)
     OR (e.numeric_precision IS NOT NULL AND c.numeric_precision::integer IS DISTINCT FROM e.numeric_precision)
     OR (e.numeric_scale IS NOT NULL AND c.numeric_scale::integer IS DISTINCT FROM e.numeric_scale)
     OR (e.datetime_precision IS NOT NULL AND c.datetime_precision::integer IS DISTINCT FROM e.datetime_precision)
     OR c.is_nullable <> e.is_nullable
     OR (c.column_default IS NOT NULL) <> e.has_default
     OR (c.is_identity = 'YES') <> e.is_identity
     OR coalesce(c.identity_generation,'') <> coalesce(e.identity_generation,'')
     OR c.is_generated <> e.is_generated
     OR (c.generation_expression IS NOT NULL) <> e.has_generation_expression
     OR (e.default_marker_kind = 'literal' AND position(e.default_marker IN coalesce(c.column_default,'')) = 0)
     OR (e.default_marker_kind = 'function' AND position(e.default_marker IN replace(regexp_replace(coalesce(c.column_default,''),E'\\s+','','g'),'"','')) = 0)
     OR (e.default_marker_kind = 'keyword' AND position(e.default_marker IN lower(coalesce(c.column_default,''))) = 0)
     OR (e.default_marker_kind = 'number' AND coalesce(c.column_default,'') !~ ('(^|[^0-9.])' || e.default_marker || '([^0-9.]|$)'))
     OR (e.has_generation_expression AND regexp_replace(replace(lower(coalesce(c.generation_expression,'')),'"',''),E'\\s+','','g') <> e.generation_expression)
), actual_columns_check AS (
  SELECT c.table_name, c.column_name
  FROM information_schema.columns c
  JOIN expected_tables t ON t.name = c.table_name
  WHERE c.table_schema = 'public'
    AND NOT EXISTS (SELECT 1 FROM expected_columns e WHERE e.table_name = c.table_name AND e.column_name = c.column_name)
), required_constraints(name, kind) AS (VALUES
  ('purchase_items_pkey','p'), ('purchase_items_cost_status_check','c'),
  ('purchase_items_unit_cost_finite_nonnegative_check','c'),
  ('inventory_cost_layers_pkey','p'), ('inventory_cost_layers_business_product_fkey','f'),
  ('inventory_cost_layers_source_movement_id_fkey','f'), ('inventory_cost_layers_origin_sale_item_id_fkey','f'),
  ('inventory_cost_layers_origin_sale_layer_id_fkey','f'), ('inventory_cost_layers_quantity_check','c'),
  ('inventory_cost_layers_cost_check','c'), ('inventory_cost_layers_origin_sale_consistent_check','c'),
  ('inventory_cost_allocations_pkey','p'), ('inventory_cost_allocations_layer_unique','u'),
  ('inventory_cost_allocations_layer_status_check','c'), ('inventory_cost_layer_reviews_pkey','p'),
  ('inventory_cost_layer_reviews_business_layer_fkey','f'), ('purchase_expenses_pkey','p'),
  ('purchase_expenses_purchase_fk','f'), ('purchase_expenses_amount_check','c'), ('purchase_expenses_type_check','c')
), required_indexes(name, definition_fragment) AS (VALUES
  ('inventory_cost_layers_source_movement_idx','source_movement_id'),
  ('inventory_cost_layers_single_source_movement_idx','source_movement_id'),
  ('inventory_cost_layers_return_source_layer_idx','source_movement_id, origin_sale_layer_id'),
  ('inventory_cost_layers_fifo_idx','business_id, product_id, fifo_sequence'),
  ('inventory_cost_allocations_business_sale_item_idx','business_id, sale_item_id'),
  ('inventory_cost_allocations_layer_idx','inventory_cost_layer_id'),
  ('inventory_cost_layer_reviews_layer_date_idx','business_id, inventory_cost_layer_id, reviewed_at'),
  ('purchase_expenses_purchase_idx','business_id, purchase_id')
), required_triggers(name, table_name, function_name, timing_fragment) AS (VALUES
  ('stock_movements_apply_fifo_costs','stock_movements','process_inventory_fifo_trigger','AFTER'),
  ('purchase_expenses_draft_guard','purchase_expenses','guard_purchase_expense_draft','BEFORE')
), required_policies(table_name, name, command, using_fragment, check_fragment, using_fragment_2, check_fragment_2) AS (VALUES
  ('inventory_cost_layers','inventory_cost_layers_select_owner','SELECT','owns_business','','',''),
  ('inventory_cost_allocations','inventory_cost_allocations_select_owner','SELECT','owns_business','','',''),
  ('inventory_cost_layer_reviews','inventory_cost_layer_reviews_select_owner','SELECT','owns_business','','',''),
  ('purchase_expenses','purchase_expenses_owner_select','SELECT','owns_business','','',''),
  ('purchase_expenses','purchase_expenses_owner_insert','INSERT','','owns_business','','draft'),
  ('purchase_expenses','purchase_expenses_owner_update','UPDATE','owns_business','owns_business','draft','draft'),
  ('purchase_expenses','purchase_expenses_owner_delete','DELETE','owns_business','','draft','')
), missing_tables AS (
  SELECT e.name FROM expected_tables e LEFT JOIN pg_class c ON c.relname=e.name
    AND c.relnamespace='public'::regnamespace
  WHERE c.oid IS NULL OR c.relkind <> 'r'
), unexpected_tables AS (
  SELECT c.relname FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
  WHERE n.nspname='public' AND c.relkind='r'
    AND NOT EXISTS (SELECT 1 FROM expected_tables e WHERE e.name=c.relname)
    AND NOT EXISTS (SELECT 1 FROM pg_depend d JOIN pg_extension x ON x.oid=d.refobjid
      WHERE d.classid='pg_class'::regclass AND d.objid=c.oid AND d.deptype='e')
), missing_policies AS (
  SELECT e.table_name, e.name FROM required_policies e
  LEFT JOIN pg_policies p ON p.schemaname='public' AND p.tablename=e.table_name AND p.policyname=e.name
  WHERE p.policyname IS NULL
     OR p.cmd <> e.command
     OR NOT (p.roles @> ARRAY['authenticated']::name[] AND p.roles <@ ARRAY['authenticated']::name[])
     OR (e.using_fragment <> '' AND position(e.using_fragment IN lower(coalesce(p.qual,''))) = 0)
     OR (e.check_fragment <> '' AND position(e.check_fragment IN lower(coalesce(p.with_check,''))) = 0)
     OR (e.using_fragment_2 <> '' AND position(e.using_fragment_2 IN lower(coalesce(p.qual,''))) = 0)
     OR (e.check_fragment_2 <> '' AND position(e.check_fragment_2 IN lower(coalesce(p.with_check,''))) = 0)
), missing_functions AS (
  SELECT name FROM expected_function_names e WHERE NOT EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname=e.name
  )
), missing_function_signatures AS (
  SELECT e.signature FROM expected_function_signatures e WHERE to_regprocedure(e.signature) IS NULL
), missing_function_parameters AS (
  SELECT e.signature, e.parameter_position, e.parameter_name
  FROM expected_function_parameters e
  LEFT JOIN pg_proc p ON p.oid=to_regprocedure(e.signature)
  WHERE p.oid IS NULL OR p.proargnames[e.parameter_position] IS DISTINCT FROM e.parameter_name
), missing_function_arities AS (
  SELECT e.name, e.argument_count FROM expected_function_arities e WHERE NOT EXISTS (
    SELECT 1 FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
    WHERE n.nspname='public' AND p.proname=e.name AND p.pronargs=e.argument_count
  )
), missing_source_constraints AS (
  SELECT e.name FROM expected_constraints e WHERE NOT EXISTS (
    SELECT 1 FROM pg_constraint c JOIN pg_namespace n ON n.oid=c.connamespace
    WHERE n.nspname='public' AND c.conname=e.name
  )
), missing_source_indexes AS (
  SELECT e.name FROM expected_indexes e WHERE NOT EXISTS (
    SELECT 1 FROM pg_indexes i WHERE i.schemaname='public' AND i.indexname=e.name
  )
), missing_source_triggers AS (
  SELECT e.name, e.table_name FROM expected_triggers e WHERE NOT EXISTS (
    SELECT 1 FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid
    JOIN pg_namespace n ON n.oid=c.relnamespace JOIN pg_proc f ON f.oid=t.tgfoid
    WHERE n.nspname='public' AND t.tgname=e.name AND c.relname=e.table_name
      AND f.proname=e.function_name AND NOT t.tgisinternal
      AND position(e.timing IN upper(pg_get_triggerdef(t.oid))) > 0
      AND t.tgtype=e.trigger_type
  )
), missing_source_policies AS (
  SELECT e.table_name, e.name FROM expected_policy_specs e
  LEFT JOIN pg_policies p ON p.schemaname='public' AND p.tablename=e.table_name AND p.policyname=e.name
  WHERE p.policyname IS NULL OR p.cmd <> e.command
    OR coalesce((SELECT array_agg(role_name ORDER BY role_name) FROM unnest(p.roles) AS r(role_name)), ARRAY[]::name[]) <> e.roles
    OR e.has_using <> (p.qual IS NOT NULL)
    OR e.has_check <> (p.with_check IS NOT NULL)
    OR (e.requires_owns AND position('owns_business' IN lower(coalesce(p.qual,'') || ' ' || coalesce(p.with_check,''))) = 0)
    OR (e.requires_uid AND position('uid' IN lower(coalesce(p.qual,'') || ' ' || coalesce(p.with_check,''))) = 0)
    OR (e.requires_owner AND position('owner_id' IN lower(coalesce(p.qual,'') || ' ' || coalesce(p.with_check,''))) = 0)
), unexpected_policies AS (
  SELECT p.tablename, p.policyname FROM pg_policies p
  WHERE p.schemaname='public' AND NOT EXISTS (
    SELECT 1 FROM expected_policy_specs e WHERE e.table_name=p.tablename AND e.name=p.policyname
  )
), missing_primary_keys AS (
  SELECT e.name FROM expected_tables e
  LEFT JOIN pg_class c ON c.relname=e.name AND c.relnamespace='public'::regnamespace
  WHERE NOT EXISTS (SELECT 1 FROM pg_constraint k WHERE k.conrelid=c.oid AND k.contype='p')
), bad_foreign_keys AS (
  SELECT e.name FROM expected_constraints e
  LEFT JOIN pg_constraint c ON c.conname=e.name AND c.connamespace='public'::regnamespace
  WHERE (right(e.name,5) = '_fkey' OR right(e.name,3) = '_fk')
    AND (c.oid IS NULL OR c.contype <> 'f' OR NOT c.convalidated)
), bad_fk_targets AS (
  SELECT e.name FROM required_fk_targets e
  LEFT JOIN pg_constraint c ON c.conname=e.name AND c.connamespace='public'::regnamespace
  LEFT JOIN pg_class target ON target.oid=c.confrelid
  LEFT JOIN pg_namespace target_schema ON target_schema.oid=target.relnamespace
  WHERE c.oid IS NULL OR c.contype <> 'f' OR target.relname <> e.referenced_table
    OR target_schema.nspname <> e.referenced_schema
    OR ARRAY(SELECT a.attname::text FROM unnest(c.conkey) WITH ORDINALITY k(attnum,ord)
      JOIN pg_attribute a ON a.attrelid=c.conrelid AND a.attnum=k.attnum ORDER BY k.ord) <> e.source_columns
    OR ARRAY(SELECT a.attname::text FROM unnest(c.confkey) WITH ORDINALITY k(attnum,ord)
      JOIN pg_attribute a ON a.attrelid=c.confrelid AND a.attnum=k.attnum ORDER BY k.ord) <> e.target_columns
), bad_view_definitions AS (
  SELECT e.name FROM required_view_definitions e
  LEFT JOIN pg_class c ON c.relname=e.name AND c.relnamespace='public'::regnamespace
  WHERE c.oid IS NULL OR position(lower(e.body_fragment) IN lower(pg_get_viewdef(c.oid,true))) = 0
), unexpected_views AS (
  SELECT c.relname FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
  WHERE n.nspname='public' AND c.relkind='v'
    AND NOT EXISTS (SELECT 1 FROM expected_views e WHERE e.name=c.relname)
    AND NOT EXISTS (SELECT 1 FROM pg_depend d JOIN pg_extension x ON x.oid=d.refobjid
      WHERE d.classid='pg_class'::regclass AND d.objid=c.oid AND d.deptype='e')
), bad_triggers AS (
  SELECT e.name FROM required_triggers e
  LEFT JOIN pg_trigger t ON t.tgname=e.name AND NOT t.tgisinternal
  LEFT JOIN pg_class c ON c.oid=t.tgrelid
  LEFT JOIN pg_namespace n ON n.oid=c.relnamespace AND n.nspname='public'
  LEFT JOIN pg_proc f ON f.oid=t.tgfoid
  WHERE t.oid IS NULL OR c.relname <> e.table_name OR f.proname <> e.function_name
     OR position(e.timing_fragment IN upper(pg_get_triggerdef(t.oid))) = 0
), unexpected_triggers AS (
  SELECT t.tgname, c.relname AS table_name FROM pg_trigger t
  JOIN pg_class c ON c.oid=t.tgrelid JOIN pg_namespace n ON n.oid=c.relnamespace
  JOIN pg_proc f ON f.oid=t.tgfoid
  WHERE n.nspname='public' AND NOT t.tgisinternal
    AND NOT EXISTS (SELECT 1 FROM expected_triggers e
      WHERE e.name=t.tgname AND e.table_name=c.relname AND e.function_name=f.proname)
), bad_constraints AS (
  SELECT e.name FROM required_constraints e
  LEFT JOIN pg_constraint c ON c.conname=e.name AND c.connamespace='public'::regnamespace
  LEFT JOIN pg_index backing_index ON backing_index.indexrelid=c.conindid
  WHERE c.oid IS NULL OR c.contype <> e.kind
     OR (c.contype IN ('p','u') AND (backing_index.indexrelid IS NULL OR NOT backing_index.indisvalid OR NOT backing_index.indisready))
), bad_indexes AS (
  SELECT e.name FROM required_indexes e
  LEFT JOIN pg_indexes i ON i.schemaname='public' AND i.indexname=e.name
  WHERE i.indexname IS NULL OR position(e.definition_fragment IN replace(i.indexdef,'(','')) = 0
), unexpected_indexes AS (
  SELECT i.indexname FROM pg_indexes i
  JOIN pg_class idx ON idx.relname=i.indexname AND idx.relnamespace='public'::regnamespace
  WHERE i.schemaname='public'
    AND NOT EXISTS (SELECT 1 FROM expected_indexes e WHERE e.name=i.indexname)
    AND NOT EXISTS (SELECT 1 FROM pg_constraint c WHERE c.conindid=idx.oid AND c.contype IN ('p','u'))
    AND NOT EXISTS (SELECT 1 FROM pg_depend d JOIN pg_extension x ON x.oid=d.refobjid
      WHERE d.classid='pg_class'::regclass AND d.objid=idx.oid AND d.deptype='e')
), bad_core_functions AS (
  SELECT e.signature FROM core_function_bodies e
  LEFT JOIN pg_proc p ON p.oid=to_regprocedure(e.signature)
  WHERE p.oid IS NULL OR NOT p.prosecdef
     OR position(lower(e.body_fragment) IN lower(coalesce(p.prosrc,''))) = 0
     OR NOT coalesce(p.proconfig,ARRAY[]::text[]) @> ARRAY['search_path=""']::text[]
), bad_views AS (
  SELECT e.name FROM expected_views e
  LEFT JOIN pg_class c ON c.relname=e.name AND c.relnamespace='public'::regnamespace
  WHERE c.oid IS NULL OR c.relkind <> 'v'
), bad_views_security AS (
  SELECT v.relname FROM pg_class v JOIN pg_namespace n ON n.oid=v.relnamespace
  WHERE n.nspname='public' AND v.relname IN ('cash_account_balances','product_stock','purchase_financial_summary','purchase_totals',
    'inventory_fifo_product_balances','inventory_fifo_sale_costs','inventory_fifo_return_cogs')
    AND NOT ('security_invoker=true' = ANY(coalesce(v.reloptions, ARRAY[]::text[])))
), bad_rls AS (
  SELECT t.name FROM expected_tables t
  JOIN pg_class c ON c.relname=t.name AND c.relnamespace='public'::regnamespace
  WHERE NOT c.relrowsecurity
), unexpected_functions AS (
  SELECT p.proname, pg_get_function_identity_arguments(p.oid) AS arguments
  FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname='public'
    AND NOT EXISTS (SELECT 1 FROM expected_function_signatures e WHERE to_regprocedure(e.signature)=p.oid)
    AND NOT EXISTS (SELECT 1 FROM pg_depend d JOIN pg_extension x ON x.oid=d.refobjid
      WHERE d.classid='pg_proc'::regclass AND d.objid=p.oid AND d.deptype='e')
),
report AS (
  SELECT
    (SELECT coalesce(jsonb_agg(name ORDER BY name),'[]'::jsonb) FROM missing_tables) AS missing_tables,
    (SELECT coalesce(jsonb_agg(relname ORDER BY relname),'[]'::jsonb) FROM unexpected_tables) AS unexpected_tables,
    (SELECT coalesce(jsonb_agg(jsonb_build_array(table_name,column_name) ORDER BY table_name,column_name),'[]'::jsonb) FROM expected_columns_check) AS missing_columns,
    (SELECT coalesce(jsonb_agg(jsonb_build_array(table_name,column_name) ORDER BY table_name,column_name),'[]'::jsonb) FROM actual_columns_check) AS unexpected_columns,
    (SELECT coalesce(jsonb_agg(name ORDER BY name),'[]'::jsonb) FROM bad_constraints) AS bad_constraints,
    (SELECT coalesce(jsonb_agg(name ORDER BY name),'[]'::jsonb) FROM missing_primary_keys) AS missing_primary_keys,
    (SELECT coalesce(jsonb_agg(name ORDER BY name),'[]'::jsonb) FROM bad_foreign_keys) AS bad_foreign_keys,
    (SELECT coalesce(jsonb_agg(name ORDER BY name),'[]'::jsonb) FROM bad_fk_targets) AS bad_fk_targets,
    (SELECT coalesce(jsonb_agg(name ORDER BY name),'[]'::jsonb) FROM missing_source_constraints) AS missing_source_constraints,
    (SELECT coalesce(jsonb_agg(name ORDER BY name),'[]'::jsonb) FROM bad_indexes) AS bad_indexes,
    (SELECT coalesce(jsonb_agg(name ORDER BY name),'[]'::jsonb) FROM missing_source_indexes) AS missing_source_indexes,
    (SELECT coalesce(jsonb_agg(name ORDER BY name),'[]'::jsonb) FROM bad_views) AS bad_views,
    (SELECT coalesce(jsonb_agg(name ORDER BY name),'[]'::jsonb) FROM bad_view_definitions) AS bad_view_definitions,
    (SELECT coalesce(jsonb_agg(relname ORDER BY relname),'[]'::jsonb) FROM bad_views_security) AS views_without_security_invoker,
    (SELECT coalesce(jsonb_agg(name ORDER BY name),'[]'::jsonb) FROM missing_functions) AS missing_functions,
    (SELECT coalesce(jsonb_agg(signature ORDER BY signature),'[]'::jsonb) FROM missing_function_signatures) AS missing_function_signatures,
    (SELECT coalesce(jsonb_agg(jsonb_build_object('signature',signature,'position',parameter_position,'name',parameter_name) ORDER BY signature,parameter_position),'[]'::jsonb) FROM missing_function_parameters) AS missing_function_parameters,
    (SELECT coalesce(jsonb_agg(jsonb_build_array(name,argument_count) ORDER BY name,argument_count),'[]'::jsonb) FROM missing_function_arities) AS missing_function_arities,
    (SELECT coalesce(jsonb_agg(signature ORDER BY signature),'[]'::jsonb) FROM bad_core_functions) AS bad_core_functions,
    (SELECT coalesce(jsonb_agg(name ORDER BY name),'[]'::jsonb) FROM missing_source_triggers) AS missing_source_triggers,
    (SELECT coalesce(jsonb_agg(jsonb_build_array(table_name,name) ORDER BY table_name,name),'[]'::jsonb) FROM missing_source_policies) AS missing_source_policies,
    (SELECT coalesce(jsonb_agg(jsonb_build_array(tablename,policyname) ORDER BY tablename,policyname),'[]'::jsonb) FROM unexpected_policies) AS unexpected_policies,
    (SELECT coalesce(jsonb_agg(relname ORDER BY relname),'[]'::jsonb) FROM unexpected_views) AS unexpected_views,
    (SELECT coalesce(jsonb_agg(jsonb_build_array(tgname,table_name) ORDER BY table_name,tgname),'[]'::jsonb) FROM unexpected_triggers) AS unexpected_triggers,
    (SELECT coalesce(jsonb_agg(indexname ORDER BY indexname),'[]'::jsonb) FROM unexpected_indexes) AS unexpected_indexes,
    (SELECT coalesce(jsonb_agg(jsonb_build_array(proname,arguments) ORDER BY proname,arguments),'[]'::jsonb) FROM unexpected_functions) AS unexpected_functions,
    (SELECT coalesce(jsonb_agg(name ORDER BY name),'[]'::jsonb) FROM bad_triggers) AS bad_triggers,
    (SELECT coalesce(jsonb_agg(name ORDER BY name),'[]'::jsonb) FROM bad_rls) AS rls_disabled_tables,
    (SELECT coalesce(jsonb_agg(name ORDER BY name),'[]'::jsonb) FROM missing_policies) AS missing_or_weak_policies,
    jsonb_build_object(
      'authenticated_purchase_expenses',
        has_table_privilege('authenticated','public.purchase_expenses','SELECT')
        AND has_table_privilege('authenticated','public.purchase_expenses','INSERT')
        AND has_table_privilege('authenticated','public.purchase_expenses','UPDATE')
        AND has_table_privilege('authenticated','public.purchase_expenses','DELETE'),
      'anon_purchase_expenses_denied',
        NOT has_table_privilege('anon','public.purchase_expenses','SELECT')
        AND NOT has_table_privilege('anon','public.purchase_expenses','INSERT')
        AND NOT has_table_privilege('anon','public.purchase_expenses','UPDATE')
        AND NOT has_table_privilege('anon','public.purchase_expenses','DELETE'),
      'authenticated_fifo_read', has_table_privilege('authenticated','public.inventory_cost_layers','SELECT')
        AND has_table_privilege('authenticated','public.inventory_cost_allocations','SELECT')
        AND has_table_privilege('authenticated','public.inventory_cost_layer_reviews','SELECT'),
      'authenticated_fifo_write_denied',
        NOT has_table_privilege('authenticated','public.inventory_cost_layers','INSERT')
        AND NOT has_table_privilege('authenticated','public.inventory_cost_layers','UPDATE')
        AND NOT has_table_privilege('authenticated','public.inventory_cost_layers','DELETE')
        AND NOT has_table_privilege('authenticated','public.inventory_cost_allocations','INSERT')
        AND NOT has_table_privilege('authenticated','public.inventory_cost_allocations','UPDATE')
        AND NOT has_table_privilege('authenticated','public.inventory_cost_allocations','DELETE')
        AND NOT has_table_privilege('authenticated','public.inventory_cost_layer_reviews','INSERT')
        AND NOT has_table_privilege('authenticated','public.inventory_cost_layer_reviews','UPDATE')
        AND NOT has_table_privilege('authenticated','public.inventory_cost_layer_reviews','DELETE'),
      'purchase_rpc_auth_only', has_function_privilege('authenticated','public.add_purchase_item_with_cost_status(uuid,uuid,uuid,integer,numeric,text)','EXECUTE')
        AND NOT has_function_privilege('anon','public.add_purchase_item_with_cost_status(uuid,uuid,uuid,integer,numeric,text)','EXECUTE')
        AND NOT EXISTS (
          SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
          WHERE p.oid=to_regprocedure('public.add_purchase_item_with_cost_status(uuid,uuid,uuid,integer,numeric,text)')
            AND a.grantee=0 AND a.privilege_type='EXECUTE'
        ),
      'audited_review_auth_only', has_function_privilege('authenticated','public.review_inventory_cost_layer(uuid,uuid,numeric,text,text)','EXECUTE')
        AND NOT has_function_privilege('anon','public.review_inventory_cost_layer(uuid,uuid,numeric,text,text)','EXECUTE')
        AND NOT EXISTS (
          SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
          WHERE p.oid=to_regprocedure('public.review_inventory_cost_layer(uuid,uuid,numeric,text,text)')
            AND a.grantee=0 AND a.privilege_type='EXECUTE'
        ),
      'expense_guard_not_callable', NOT has_function_privilege('authenticated','public.guard_purchase_expense_draft()','EXECUTE')
        AND NOT has_function_privilege('anon','public.guard_purchase_expense_draft()','EXECUTE')
        AND NOT EXISTS (
          SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
          WHERE p.oid=to_regprocedure('public.guard_purchase_expense_draft()')
            AND a.grantee=0 AND a.privilege_type='EXECUTE'
        ),
      'product_cost_review_authenticated_select_only',
        has_table_privilege('authenticated','public.product_cost_reviews','SELECT')
        AND NOT has_table_privilege('authenticated','public.product_cost_reviews','INSERT')
        AND NOT has_table_privilege('authenticated','public.product_cost_reviews','UPDATE')
        AND NOT has_table_privilege('authenticated','public.product_cost_reviews','DELETE')
        AND NOT has_table_privilege('anon','public.product_cost_reviews','SELECT')
        AND NOT has_table_privilege('service_role','public.product_cost_reviews','SELECT'),
      'product_cost_review_rpc_authenticated_only',
        has_function_privilege('authenticated','public.review_product_catalog_cost(uuid,uuid,text,text)','EXECUTE')
        AND NOT has_function_privilege('anon','public.review_product_catalog_cost(uuid,uuid,text,text)','EXECUTE')
        AND NOT has_function_privilege('service_role','public.review_product_catalog_cost(uuid,uuid,text,text)','EXECUTE')
        AND NOT EXISTS (
          SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
          WHERE p.oid=to_regprocedure('public.review_product_catalog_cost(uuid,uuid,text,text)')
            AND a.grantee=0 AND a.privilege_type='EXECUTE'
        ),
      'product_cost_review_trigger_guard_not_callable',
        NOT has_function_privilege('authenticated','public.guard_product_cost_review()','EXECUTE')
        AND NOT has_function_privilege('anon','public.guard_product_cost_review()','EXECUTE')
        AND NOT EXISTS (
          SELECT 1 FROM pg_proc p CROSS JOIN LATERAL aclexplode(coalesce(p.proacl,acldefault('f',p.proowner))) a
          WHERE p.oid=to_regprocedure('public.guard_product_cost_review()')
            AND a.grantee=0 AND a.privilege_type='EXECUTE'
        ),
      'cash_balance_view_anon_denied',
        NOT has_table_privilege('anon','public.cash_account_balances','SELECT')
        AND NOT has_table_privilege('anon','public.cash_account_balances','INSERT')
        AND NOT has_table_privilege('anon','public.cash_account_balances','UPDATE')
        AND NOT has_table_privilege('anon','public.cash_account_balances','DELETE')
        AND NOT has_table_privilege('anon','public.cash_account_balances','TRUNCATE')
        AND NOT has_table_privilege('anon','public.cash_account_balances','REFERENCES')
        AND NOT has_table_privilege('anon','public.cash_account_balances','TRIGGER')
        AND NOT EXISTS (
          SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
          CROSS JOIN LATERAL aclexplode(coalesce(c.relacl,acldefault('r',c.relowner))) a
          WHERE n.nspname='public' AND c.relname='cash_account_balances'
            AND a.grantee=(SELECT oid FROM pg_roles WHERE rolname='anon')
        ),
      'cash_balance_view_public_denied', NOT EXISTS (
        SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
        CROSS JOIN LATERAL aclexplode(coalesce(c.relacl,acldefault('r',c.relowner))) a
        WHERE n.nspname='public' AND c.relname='cash_account_balances' AND a.grantee=0
      ),
      'cash_balance_view_authenticated_select_only',
        has_table_privilege('authenticated','public.cash_account_balances','SELECT')
        AND NOT has_table_privilege('authenticated','public.cash_account_balances','INSERT')
        AND NOT has_table_privilege('authenticated','public.cash_account_balances','UPDATE')
        AND NOT has_table_privilege('authenticated','public.cash_account_balances','DELETE')
        AND NOT has_table_privilege('authenticated','public.cash_account_balances','TRUNCATE')
        AND NOT has_table_privilege('authenticated','public.cash_account_balances','REFERENCES')
        AND NOT has_table_privilege('authenticated','public.cash_account_balances','TRIGGER')
        AND (SELECT array_agg(a.privilege_type::text ORDER BY a.privilege_type)
          FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
          CROSS JOIN LATERAL aclexplode(coalesce(c.relacl,acldefault('r',c.relowner))) a
          WHERE n.nspname='public' AND c.relname='cash_account_balances'
            AND a.grantee=(SELECT oid FROM pg_roles WHERE rolname='authenticated'))=ARRAY['SELECT']::text[],
      'cash_balance_view_service_role_select_only',
        has_table_privilege('service_role','public.cash_account_balances','SELECT')
        AND NOT has_table_privilege('service_role','public.cash_account_balances','INSERT')
        AND NOT has_table_privilege('service_role','public.cash_account_balances','UPDATE')
        AND NOT has_table_privilege('service_role','public.cash_account_balances','DELETE')
        AND NOT has_table_privilege('service_role','public.cash_account_balances','TRUNCATE')
        AND NOT has_table_privilege('service_role','public.cash_account_balances','REFERENCES')
        AND NOT has_table_privilege('service_role','public.cash_account_balances','TRIGGER')
        AND (SELECT array_agg(a.privilege_type::text ORDER BY a.privilege_type)
          FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
          CROSS JOIN LATERAL aclexplode(coalesce(c.relacl,acldefault('r',c.relowner))) a
          WHERE n.nspname='public' AND c.relname='cash_account_balances'
            AND a.grantee=(SELECT oid FROM pg_roles WHERE rolname='service_role'))=ARRAY['SELECT']::text[]
    ) AS grants,
    (SELECT count(*) FROM expected_tables) AS expected_table_count,
    (SELECT count(*) FROM expected_columns) AS expected_column_count,
    (SELECT count(*) FROM pg_policies WHERE schemaname='public') AS observed_public_policy_count,
    (SELECT count(*) FROM supabase_migrations.schema_migrations) AS applied_post_baseline_migrations
)
SELECT to_jsonb(report) || jsonb_build_object(
  'structure_ok',
    missing_tables='[]'::jsonb AND unexpected_tables='[]'::jsonb
    AND missing_columns='[]'::jsonb AND unexpected_columns='[]'::jsonb
    AND bad_constraints='[]'::jsonb AND missing_source_constraints='[]'::jsonb
    AND missing_primary_keys='[]'::jsonb AND bad_foreign_keys='[]'::jsonb AND bad_fk_targets='[]'::jsonb
    AND bad_indexes='[]'::jsonb AND missing_source_indexes='[]'::jsonb AND bad_views='[]'::jsonb
    AND bad_view_definitions='[]'::jsonb
    AND views_without_security_invoker='[]'::jsonb AND missing_functions='[]'::jsonb
    AND missing_function_signatures='[]'::jsonb AND missing_function_parameters='[]'::jsonb AND missing_function_arities='[]'::jsonb AND bad_core_functions='[]'::jsonb
    AND missing_source_triggers='[]'::jsonb AND missing_source_policies='[]'::jsonb
    AND unexpected_triggers='[]'::jsonb AND unexpected_policies='[]'::jsonb AND unexpected_views='[]'::jsonb
    AND unexpected_indexes='[]'::jsonb AND unexpected_functions='[]'::jsonb
    AND bad_triggers='[]'::jsonb AND rls_disabled_tables='[]'::jsonb AND missing_or_weak_policies='[]'::jsonb
    AND (grants->>'authenticated_purchase_expenses')::boolean
    AND (grants->>'anon_purchase_expenses_denied')::boolean
    AND (grants->>'authenticated_fifo_read')::boolean
    AND (grants->>'authenticated_fifo_write_denied')::boolean
    AND (grants->>'purchase_rpc_auth_only')::boolean
    AND (grants->>'audited_review_auth_only')::boolean
    AND (grants->>'expense_guard_not_callable')::boolean
    AND (grants->>'product_cost_review_authenticated_select_only')::boolean
    AND (grants->>'product_cost_review_rpc_authenticated_only')::boolean
    AND (grants->>'product_cost_review_trigger_guard_not_callable')::boolean
    AND (grants->>'cash_balance_view_anon_denied')::boolean
    AND (grants->>'cash_balance_view_public_denied')::boolean
    AND (grants->>'cash_balance_view_authenticated_select_only')::boolean
    AND (grants->>'cash_balance_view_service_role_select_only')::boolean
    AND applied_post_baseline_migrations=6
) AS isolated_schema_check
FROM report;
"@

    # Keep the full read-only inventory query in a file to avoid Windows' process
    # command-line length limit. The CLI remains explicitly scoped to TempRoot.
    if ($script:ProjectId -ceq 'elite-gamma-manager' -or -not (Test-Path -LiteralPath $script:TempRoot -PathType Container)) {
        throw 'Refusing structural query: the isolated project identity or workdir is invalid.'
    }
    $trimmedStructureQuery = $structureQuery.Trim()
    if ($trimmedStructureQuery -notmatch '(?is)^WITH\b' -or
        ([regex]::Matches($trimmedStructureQuery, ';').Count -ne 1) -or
        -not $trimmedStructureQuery.EndsWith(';') -or
        $structureQuery -match '(?im)^\s*(?:INSERT|UPDATE|DELETE|MERGE|CREATE|ALTER|DROP|TRUNCATE|GRANT|REVOKE|CALL|DO|COPY)\b') {
        throw 'Structural inventory SQL must be one read-only WITH query; refusing to invoke Supabase CLI.'
    }
    $structureQueryFile = Join-Path $script:TempRoot 'structure-inventory.sql'
    $structureQueryFileFullPath = [System.IO.Path]::GetFullPath($structureQueryFile)
    $tempRootFullPath = [System.IO.Path]::GetFullPath($script:TempRoot).TrimEnd([System.IO.Path]::DirectorySeparatorChar) + [System.IO.Path]::DirectorySeparatorChar
    if (-not $structureQueryFileFullPath.StartsWith($tempRootFullPath, [System.StringComparison]::OrdinalIgnoreCase)) {
        throw 'Structural SQL file path resolves outside the isolated temporary workdir.'
    }
    $utf8NoBom = [System.Text.UTF8Encoding]::new($false)
    [System.IO.File]::WriteAllText($structureQueryFileFullPath, $structureQuery, $utf8NoBom)
    if (-not (Test-Path -LiteralPath $structureQueryFileFullPath -PathType Leaf)) {
        throw 'Structural inventory SQL file was not created.'
    }
    $writtenStructureQuery = [System.IO.File]::ReadAllText($structureQueryFileFullPath, $utf8NoBom)
    $writtenStructureBytes = [System.IO.File]::ReadAllBytes($structureQueryFileFullPath)
    if (-not $writtenStructureBytes.Length -or $writtenStructureQuery -cne $structureQuery -or
        ($writtenStructureBytes.Length -ge 3 -and $writtenStructureBytes[0] -eq 0xEF -and
          $writtenStructureBytes[1] -eq 0xBB -and $writtenStructureBytes[2] -eq 0xBF)) {
        throw 'Structural inventory SQL file is empty, changed during writing, or contains a UTF-8 BOM.'
    }

    $structureStderrFile = Join-Path $script:TempRoot 'structure-inventory.stderr.log'
    $structureCapture = Invoke-ExternalCommandCapture `
        -FilePath $script:SupabaseCli `
        -ArgumentList @('db','query','--read-only','--file',$structureQueryFileFullPath,'--workdir',$script:TempRoot) `
        -StandardErrorPath $structureStderrFile
    $structureStdout = $structureCapture.StdOut
    $structureStderr = $structureCapture.StdErr
    $structureExitCode = $structureCapture.ExitCode
    if ($structureExitCode -ne 0) {
        throw "Could not inspect reconstructed schema. Exit code: $structureExitCode`nSTDOUT:`n$structureStdout`nSTDERR:`n$structureStderr"
    }
    if (-not [string]::IsNullOrWhiteSpace($structureStderr)) {
        Write-Host "Supabase CLI diagnostics (stderr):`n$structureStderr"
    }
    $structureOutput = $structureStdout
    Write-Host $structureOutput
    if ($structureOutput -notmatch '"structure_ok"\s*:\s*true') { throw 'The schema inventory or security checks found a mismatch.' }

    Write-Host 'Running pgTAP against the isolated reconstruction.'
    $testOutput = & $script:SupabaseCli test db --workdir $script:TempRoot 2>&1 | Out-String
    Write-Host $testOutput
    if ($LASTEXITCODE -ne 0) { throw 'pgTAP failed on the isolated reconstruction.' }
    if ($testOutput -notmatch '(?i)Tests\s*=\s*135' -or $testOutput -notmatch '(?i)Result:\s*PASS') {
        throw 'pgTAP exited successfully but did not report exactly 135 passing tests.'
    }

    Write-Host 'Isolated reconstruction and pgTAP completed. The temporary stack is intentionally retained.'
    Write-RetentionInstructions
}
catch {
    $caughtError = $_
    [Console]::Error.WriteLine('=== Supabase rebuild validator failure ===')
    [Console]::Error.WriteLine('Exception.ToString():')
    [Console]::Error.WriteLine($caughtError.Exception.ToString())

    $errorInvocation = $caughtError.InvocationInfo
    if ($errorInvocation) {
        [Console]::Error.WriteLine('InvocationInfo.PositionMessage:')
        [Console]::Error.WriteLine($errorInvocation.PositionMessage)
        [Console]::Error.WriteLine(('Original error line: {0}; column: {1}' -f $errorInvocation.ScriptLineNumber, $errorInvocation.OffsetInLine))
    } else {
        [Console]::Error.WriteLine('InvocationInfo.PositionMessage: unavailable')
        [Console]::Error.WriteLine('Original error line/column: unavailable')
    }

    $caughtStackTrace = $caughtError.ScriptStackTrace
    if (-not $caughtStackTrace -and $caughtError.Exception) {
        $caughtStackTrace = $caughtError.Exception.StackTrace
    }
    [Console]::Error.WriteLine('ScriptStackTrace:')
    [Console]::Error.WriteLine([string]$caughtStackTrace)

    if ($script:ProjectId) { [Console]::Error.WriteLine("Temporary project_id: $script:ProjectId") }
    if ($script:TempRoot) { [Console]::Error.WriteLine("Temporary directory: $script:TempRoot") }
    Write-RetentionInstructions
    exit 1
}
