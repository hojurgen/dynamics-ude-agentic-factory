$scriptPath = Join-Path $PSScriptRoot '..\Get-XppMetadataView.ps1'
. $scriptPath -Mode Outline -Element 'Stub'

function New-SyntheticXppWorkspace {
    param([Parameter(Mandatory)][string]$Root)

    $ref = Join-Path $Root 'RefMeta'
    $custom = Join-Path $Root 'CustomMeta'

    $refTableDir = Join-Path $ref 'SampleApp\Foundation\AxTable'
    $refClassDir = Join-Path $ref 'SampleApp\Foundation\AxClass'
    $refFormDir = Join-Path $ref 'SampleApp\Foundation\AxForm'
    $refReportDir = Join-Path $ref 'SampleApp\Foundation\AxReport'
    $refEnumDir = Join-Path $ref 'SampleApp\Foundation\AxEnum'
    $refEdtDir = Join-Path $ref 'SampleApp\Foundation\AxEdt'
    $refExtDir = Join-Path $ref 'SampleApp\Foundation\AxTableExtension'
    $refXppMetaTableDir = Join-Path $ref 'SampleApp\XppMetadata\Foundation\AxTable'
    $refBinDir = Join-Path $ref 'bin\FakeModel\AxClass'
    $refIgnoreDir = Join-Path $ref 'SampleApp\Foundation\AxIgnoreDiagnosticList'

    $customExtDir = Join-Path $custom 'CustomPkg\CustomModel\AxTableExtension'
    $customClassDir = Join-Path $custom 'CustomPkg\CustomModel\AxClass'

    foreach ($d in @(
        $refTableDir, $refClassDir, $refFormDir, $refReportDir, $refEnumDir, $refEdtDir,
        $refExtDir, $refXppMetaTableDir, $refBinDir, $refIgnoreDir,
        $customExtDir, $customClassDir
    )) {
        New-Item -ItemType Directory -Path $d -Force | Out-Null
    }

    # 1. Synthetic AxTable: DemoOrderTable
    $tableXml = @"
<?xml version="1.0" encoding="utf-8"?>
<AxTable xmlns:i="http://www.w3.org/2001/XMLSchema-instance">
	<Name>DemoOrderTable</Name>
	<SourceCode>
		<Declaration><![CDATA[
public class DemoOrderTable extends common
{
    private int cachedCount;
}
]]></Declaration>
		<Methods>
			<Method>
				<Name>validateWrite</Name>
				<Source><![CDATA[
    public boolean validateWrite()
    {
        boolean ret = super();
        if (!this.OrderId)
        {
            ret = checkFailed("@SYS100");
        }
        return ret;
    }
]]></Source>
			</Method>
			<Method>
				<Name>find</Name>
				<Source><![CDATA[
    public static DemoOrderTable find(DemoOrderId _orderId, boolean _forUpdate = false)
    {
        DemoOrderTable tbl;
        tbl.selectForUpdate(_forUpdate);
        select firstonly tbl where tbl.OrderId == _orderId;
        return tbl;
    }
]]></Source>
			</Method>
		</Methods>
	</SourceCode>
	<Label>@Demo:OrderTable</Label>
	<TableGroup>WorksheetHeader</TableGroup>
	<TitleField1>OrderId</TitleField1>
	<TitleField2>CustAccount</TitleField2>
	<CacheLookup>NotInTTS</CacheLookup>
	<ClusteredIndex>OrderIdx</ClusteredIndex>
	<PrimaryIndex>OrderIdx</PrimaryIndex>
	<FieldGroups>
		<AxTableFieldGroup>
			<Name>Identification</Name>
			<Label>@SYS5711</Label>
			<Fields>
				<AxTableFieldGroupField><DataField>OrderId</DataField></AxTableFieldGroupField>
				<AxTableFieldGroupField><DataField>CustAccount</DataField></AxTableFieldGroupField>
			</Fields>
		</AxTableFieldGroup>
		<AxTableFieldGroup>
			<Name>CreditCheck</Name>
			<Label>@Demo:CreditGroup</Label>
			<Fields>
				<AxTableFieldGroupField><DataField>CreditLimit</DataField></AxTableFieldGroupField>
			</Fields>
		</AxTableFieldGroup>
	</FieldGroups>
	<Fields>
		<AxTableField xmlns="" i:type="AxTableFieldString">
			<Name>OrderId</Name>
			<ExtendedDataType>DemoOrderId</ExtendedDataType>
			<Mandatory>Yes</Mandatory>
			<Label>@Demo:OrderId</Label>
		</AxTableField>
		<AxTableField xmlns="" i:type="AxTableFieldString">
			<Name>CustAccount</Name>
			<ExtendedDataType>CustAccount</ExtendedDataType>
			<Mandatory>Yes</Mandatory>
		</AxTableField>
		<AxTableField xmlns="" i:type="AxTableFieldReal">
			<Name>CreditLimit</Name>
			<ExtendedDataType>AmountMST</ExtendedDataType>
			<Label>@Demo:CreditLimit</Label>
		</AxTableField>
		<AxTableField xmlns="" i:type="AxTableFieldEnum">
			<Name>Status</Name>
			<EnumType>DemoOrderStatus</EnumType>
		</AxTableField>
	</Fields>
	<Indexes>
		<AxTableIndex>
			<Name>OrderIdx</Name>
			<AlternateKey>Yes</AlternateKey>
			<Fields>
				<AxTableIndexField><DataField>OrderId</DataField></AxTableIndexField>
			</Fields>
		</AxTableIndex>
		<AxTableIndex>
			<Name>CustIdx</Name>
			<AllowDuplicates>Yes</AllowDuplicates>
			<Fields>
				<AxTableIndexField><DataField>CustAccount</DataField></AxTableIndexField>
			</Fields>
		</AxTableIndex>
	</Indexes>
	<Relations>
		<AxTableRelation xmlns="" i:type="AxTableRelationForeignKey">
			<Name>CustTable</Name>
			<RelatedTable>CustTable</RelatedTable>
			<Constraints>
				<AxTableRelationConstraint xmlns="" i:type="AxTableRelationConstraintField">
					<Name>CustAccount</Name>
					<Field>CustAccount</Field>
					<RelatedField>AccountNum</RelatedField>
				</AxTableRelationConstraint>
			</Constraints>
		</AxTableRelation>
	</Relations>
</AxTable>
"@
    [System.IO.File]::WriteAllText((Join-Path $refTableDir 'DemoOrderTable.xml'), $tableXml)

    # 2. Companion XppMetadata for DemoOrderTable
    $xppMetaXml = @"
<?xml version="1.0" encoding="utf-8"?>
<z:anyType xmlns:i="http://www.w3.org/2001/XMLSchema-instance" xmlns=""
	i:type="AxPropertyCollection" xmlns:z="http://schemas.microsoft.com/2003/10/Serialization/">
	<Methods>
		<Method>
			<Name>validateWrite</Name>
			<Visibility>Public</Visibility>
			<Attributes>
				<AxAttribute>
					<Name>Hookable</Name>
					<Parameters>
						<AxAttributeParameter><Type>Boolean</Type><TypeValue>False</TypeValue></AxAttributeParameter>
					</Parameters>
				</AxAttribute>
			</Attributes>
			<ReturnType><Type>Enum</Type><TypeName>boolean</TypeName></ReturnType>
		</Method>
		<Method>
			<Name>validateCreditInternal</Name>
			<Visibility>Protected</Visibility>
			<Attributes>
				<AxAttribute>
					<Name>Wrappable</Name>
					<Parameters>
						<AxAttributeParameter><Type>Boolean</Type><TypeValue>False</TypeValue></AxAttributeParameter>
					</Parameters>
				</AxAttribute>
			</Attributes>
			<ReturnType><Type>Enum</Type><TypeName>boolean</TypeName></ReturnType>
		</Method>
		<Method>
			<Name>validateReplaceable</Name>
			<Visibility>Protected</Visibility>
			<Attributes>
				<AxAttribute>
					<Name>Replaceable</Name>
					<Parameters />
				</AxAttribute>
			</Attributes>
			<ReturnType><Type>Enum</Type><TypeName>boolean</TypeName></ReturnType>
		</Method>
		<Method>
			<Name>validateFinalExplicitWrappable</Name>
			<IsFinal>true</IsFinal>
			<Visibility>Public</Visibility>
			<Attributes>
				<AxAttribute>
					<Name>Wrappable</Name>
					<Parameters>
						<AxAttributeParameter><Type>Boolean</Type><TypeValue>True</TypeValue></AxAttributeParameter>
					</Parameters>
				</AxAttribute>
			</Attributes>
			<ReturnType><Type>Enum</Type><TypeName>boolean</TypeName></ReturnType>
		</Method>
		<Method>
			<Name>validateFinalBlocked</Name>
			<IsFinal>true</IsFinal>
			<Visibility>Public</Visibility>
			<ReturnType><Type>Enum</Type><TypeName>boolean</TypeName></ReturnType>
		</Method>
		<Method>
			<Name>validatePrivateHelper</Name>
			<ReturnType><Type>Enum</Type><TypeName>boolean</TypeName></ReturnType>
		</Method>
		<Method>
			<Name>find</Name>
			<IsStatic>true</IsStatic>
			<Visibility>Public</Visibility>
			<Parameters>
				<AxMethodParameter><Type>ExtendedDataType</Type><TypeName>DemoOrderId</TypeName><Name>_orderId</Name></AxMethodParameter>
				<AxMethodParameter><Type>Enum</Type><TypeName>boolean</TypeName><DefaultValue>false</DefaultValue><Name>_forUpdate</Name></AxMethodParameter>
			</Parameters>
			<ReturnType><Type>Record</Type><TypeName>DemoOrderTable</TypeName></ReturnType>
		</Method>
	</Methods>
</z:anyType>
"@
    [System.IO.File]::WriteAllText((Join-Path $refXppMetaTableDir 'DemoOrderTable.xml'), $xppMetaXml)

    # 3. Synthetic AxForm (same name DemoOrderTable to test disambiguation + tree/filter/MaxDepth)
    $formXml = @"
<?xml version="1.0" encoding="utf-8"?>
<AxForm xmlns:i="http://www.w3.org/2001/XMLSchema-instance" xmlns="Microsoft.Dynamics.AX.Metadata.V6">
	<Name>DemoOrderTable</Name>
	<SourceCode>
		<Methods xmlns="">
			<Method>
				<Name>classDeclaration</Name>
				<Source><![CDATA[
[Form]
public class DemoOrderTable extends FormRun
{
}
]]></Source>
			</Method>
		</Methods>
	</SourceCode>
	<DataSources>
		<AxFormDataSource xmlns="">
			<Name>DemoOrderTable</Name>
			<Table>DemoOrderTable</Table>
		</AxFormDataSource>
		<AxFormDataSource xmlns="">
			<Name>CustTable</Name>
			<Table>CustTable</Table>
			<JoinSource>DemoOrderTable</JoinSource>
			<LinkType>OuterJoin</LinkType>
		</AxFormDataSource>
	</DataSources>
	<Design>
		<Caption>@Demo:OrderForm</Caption>
		<Pattern>DetailsMaster</Pattern>
		<Controls xmlns="">
			<AxFormControl xmlns="" i:type="AxFormActionPaneControl">
				<Name>MainActionPane</Name>
				<Type>ActionPane</Type>
			</AxFormControl>
			<AxFormControl xmlns="" i:type="AxFormTabControl">
				<Name>MainTab</Name>
				<Type>Tab</Type>
				<Controls>
					<AxFormControl xmlns="" i:type="AxFormTabPageControl">
						<Name>GeneralTabPage</Name>
						<Type>TabPage</Type>
						<Controls>
							<AxFormControl xmlns="" i:type="AxFormGroupControl">
								<Name>CreditGroup</Name>
								<Type>Group</Type>
								<Controls>
									<AxFormControl xmlns="" i:type="AxFormRealControl">
										<Name>CreditGroup_CreditLimit</Name>
										<Type>Real</Type>
										<DataSource>DemoOrderTable</DataSource>
										<DataField>CreditLimit</DataField>
									</AxFormControl>
									<AxFormControl xmlns="" i:type="AxFormComboBoxControl">
										<Name>CreditGroup_Blocked</Name>
										<Type>ComboBox</Type>
										<DataSource>CustTable</DataSource>
										<DataField>Blocked</DataField>
									</AxFormControl>
								</Controls>
							</AxFormControl>
						</Controls>
					</AxFormControl>
					<AxFormControl xmlns="" i:type="AxFormTabPageControl">
						<Name>OtherTabPage</Name>
						<Type>TabPage</Type>
						<Controls>
							<AxFormControl xmlns="" i:type="AxFormStringControl">
								<Name>Other_Notes</Name>
								<Type>String</Type>
								<DataSource>DemoOrderTable</DataSource>
								<DataField>Notes</DataField>
							</AxFormControl>
						</Controls>
					</AxFormControl>
				</Controls>
			</AxFormControl>
		</Controls>
	</Design>
</AxForm>
"@
    [System.IO.File]::WriteAllText((Join-Path $refFormDir 'DemoOrderTable.xml'), $formXml)

    # 4. Synthetic AxReport with an oversized fake RDL <Text> blob
    $hugeRdl = ('<Report>FAKE_RDL_PAYLOAD_SHOULD_NEVER_APPEAR ' + ('X' * 2048) + '</Report>' + "`n") * 40
    $reportXml = @"
<?xml version="1.0" encoding="utf-8"?>
<AxReport xmlns:i="http://www.w3.org/2001/XMLSchema-instance">
	<Name>DemoInvoiceReport</Name>
	<DataMethods />
	<DataSets>
		<AxReportDataSet>
			<Name>DemoInvoiceDS</Name>
			<DataSourceType>ReportDataProvider</DataSourceType>
			<Query>SELECT * FROM DemoInvoiceDP.DemoInvoiceTmp</Query>
		</AxReportDataSet>
		<AxReportDataSet>
			<Name>DemoHeaderDS</Name>
			<DataSourceType>ReportDataProvider</DataSourceType>
			<Query>SELECT * FROM DemoInvoiceDP.DemoHeaderTmp</Query>
		</AxReportDataSet>
	</DataSets>
	<DefaultParameterGroup>
		<Name>Parameters</Name>
		<ReportParameterBases>
			<AxReportParameterBase><Name>Param1</Name></AxReportParameterBase>
		</ReportParameterBases>
	</DefaultParameterGroup>
	<Designs>
		<AxReportDesign>
			<Name>Report</Name>
			<Text><![CDATA[$hugeRdl]]></Text>
		</AxReportDesign>
		<AxReportDesign>
			<Name>ReportCompact</Name>
			<Text><![CDATA[$hugeRdl]]></Text>
		</AxReportDesign>
	</Designs>
</AxReport>
"@
    [System.IO.File]::WriteAllText((Join-Path $refReportDir 'DemoInvoiceReport.xml'), $reportXml)

    # 5. Synthetic AxEnum & AxEdt
    $enumXml = @"
<?xml version="1.0" encoding="utf-8"?>
<AxEnum xmlns:i="http://www.w3.org/2001/XMLSchema-instance">
	<Name>DemoOrderStatus</Name>
	<Label>@Demo:OrderStatus</Label>
	<EnumValues>
		<AxEnumValue><Name>Open</Name><Label>@SYS1</Label></AxEnumValue>
		<AxEnumValue><Name>Approved</Name><Label>@SYS2</Label><Value>1</Value></AxEnumValue>
	</EnumValues>
</AxEnum>
"@
    [System.IO.File]::WriteAllText((Join-Path $refEnumDir 'DemoOrderStatus.xml'), $enumXml)

    $edtXml = @"
<?xml version="1.0" encoding="utf-8"?>
<AxEdt xmlns:i="http://www.w3.org/2001/XMLSchema-instance" xmlns="" i:type="AxEdtString">
	<Name>DemoOrderId</Name>
	<Extends>Num</Extends>
	<Label>@Demo:OrderId</Label>
	<StringSize>20</StringSize>
</AxEdt>
"@
    [System.IO.File]::WriteAllText((Join-Path $refEdtDir 'DemoOrderId.xml'), $edtXml)

    # 6. Synthetic extensions (Ref + Custom) plus decoy files in excluded dirs (XppMetadata, bin, AxIgnoreDiagnosticList)
    $refTblExt = '<AxTableExtension><Name>DemoOrderTable.Ref_Extension</Name><Fields /></AxTableExtension>'
    [System.IO.File]::WriteAllText((Join-Path $refExtDir 'DemoOrderTable.Ref_Extension.xml'), $refTblExt)

    $customTblExt = '<AxTableExtension><Name>DemoOrderTable.myf_Extension</Name><Fields /></AxTableExtension>'
    [System.IO.File]::WriteAllText((Join-Path $customExtDir 'DemoOrderTable.myf_Extension.xml'), $customTblExt)

    $customCoc = @"
<?xml version="1.0" encoding="utf-8"?>
<AxClass xmlns:i="http://www.w3.org/2001/XMLSchema-instance">
	<Name>DemoOrderTable_MYF_Extension</Name>
	<SourceCode>
		<Declaration><![CDATA[
[ExtensionOf(tableStr(DemoOrderTable))]
final class DemoOrderTable_MYF_Extension
{
}
]]></Declaration>
		<Methods />
	</SourceCode>
</AxClass>
"@
    [System.IO.File]::WriteAllText((Join-Path $customClassDir 'DemoOrderTable_MYF_Extension.xml'), $customCoc)

    # Decoys in excluded folders that MUST NOT be returned by -Mode Extensions
    [System.IO.File]::WriteAllText((Join-Path $refBinDir 'DecoyBin_Extension.xml'), '[ExtensionOf(tableStr(DemoOrderTable))]')
    [System.IO.File]::WriteAllText((Join-Path $refIgnoreDir 'DemoOrderTable.Ignore_Extension.xml'), '<AxIgnoreDiagnosticList />')
    $xppMetaDecoyDir = Join-Path $ref 'SampleApp\XppMetadata\Foundation\AxClass'
    New-Item -ItemType Directory -Path $xppMetaDecoyDir -Force | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $xppMetaDecoyDir 'DecoyMeta_Extension.xml'), '[ExtensionOf(tableStr(DemoOrderTable))]')

    # Synthetic class without XppMetadata (tests SourceXML fallback)
    $noMetaClass = @"
<?xml version="1.0" encoding="utf-8"?>
<AxClass xmlns:i="http://www.w3.org/2001/XMLSchema-instance">
	<Name>DemoHelper</Name>
	<SourceCode>
		<Declaration><![CDATA[
public class DemoHelper
{
}
]]></Declaration>
		<Methods>
			<Method>
				<Name>computeTotal</Name>
				<Source><![CDATA[
    [Wrappable(false)]
    public real computeTotal(real _a, real _b)
    {
        return _a + _b;
    }
]]></Source>
			</Method>
			<Method>
				<Name>formatLabel</Name>
				<Source><![CDATA[
    public static str formatLabel(str _id)
    {
        return _id;
    }
]]></Source>
			</Method>
		</Methods>
	</SourceCode>
</AxClass>
"@
    [System.IO.File]::WriteAllText((Join-Path $customClassDir 'DemoHelper.xml'), $noMetaClass)

    return [pscustomobject]@{
        Ref    = $ref
        Custom = $custom
    }
}

Describe 'Get-XppMetadataView structured read-only extractor' {
    BeforeEach {
        $case = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $case -Force | Out-Null
        $ws = New-SyntheticXppWorkspace -Root $case
    }

    It 'Outline summarizes table properties/counts, disambiguates duplicate names, and parses AxReport without RDL blobs' {
        $tableOut = Invoke-XppMetadataView -Mode Outline -Element 'DemoOrderTable' -RefMetadata $ws.Ref -CustomMetadata $ws.Custom
        $tableText = $tableOut -join "`n"

        $tableText | Should Match 'Element: DemoOrderTable \(AxTable\)'
        $tableText | Should Match 'XppMetadata: Available'
        $tableText | Should Match 'Note: Other matching types: AxForm'
        $tableText | Should Match 'TableGroup=WorksheetHeader'
        $tableText | Should Match 'PrimaryIndex=OrderIdx'
        $tableText | Should Match 'Fields=4'
        $tableText | Should Match 'FieldGroups=2'
        $tableText | Should Match 'Indexes=2'
        $tableText | Should Match 'Relations=1'
        $tableText | Should Match 'Methods=2'
        $tableText | Should Match 'Extensions: 2 metadata extension file\(s\)'

        $rptOut = Invoke-XppMetadataView -Mode Outline -Element 'DemoInvoiceReport' -Type 'AxReport' -RefMetadata $ws.Ref -CustomMetadata $ws.Custom
        $rptText = $rptOut -join "`n"

        $rptText | Should Match 'Element: DemoInvoiceReport \(AxReport\)'
        $rptText | Should Match 'Counts: DataSets=2, Designs=2'
        $rptText | Should Match 'DemoInvoiceDS \[ReportDataProvider\] \(DP=DemoInvoiceDP, Table=DemoInvoiceTmp\)'
        $rptText | Should Match 'ReportCompact'
        $rptText | Should Not Match 'FAKE_RDL_PAYLOAD_SHOULD_NEVER_APPEAR'
        ([System.Text.Encoding]::UTF8.GetByteCount($rptText)) | Should BeLessThan 4096
    }

    It 'Schema lists fields, field groups, indexes, relations, enum/EDT details and respects -Filter' {
        $allOut = Invoke-XppMetadataView -Mode Schema -Element 'DemoOrderTable' -Type 'AxTable' -RefMetadata $ws.Ref -CustomMetadata $ws.Custom
        $allText = $allOut -join "`n"

        $allText | Should Match 'Fields \(4/4\):'
        $allText | Should Match 'OrderId \| String \| DemoOrderId \| Mandatory \| @Demo:OrderId'
        $allText | Should Match 'Status \| Enum \| Enum:DemoOrderStatus \| Optional'
        $allText | Should Match 'Identification \| @SYS5711 \| Fields\(OrderId, CustAccount\)'
        $allText | Should Match 'OrderIdx \| AllowDuplicates=No \(AlternateKey\) \| Fields\(OrderId\)'
        $allText | Should Match 'CustTable \| -> CustTable \| CustAccount==AccountNum'

        $filteredOut = Invoke-XppMetadataView -Mode Schema -Element 'DemoOrderTable' -Type 'AxTable' -Filter '*Credit*' -RefMetadata $ws.Ref -CustomMetadata $ws.Custom
        $filteredText = $filteredOut -join "`n"

        $filteredText | Should Match 'Fields \(1/4\):'
        $filteredText | Should Match 'CreditLimit \| Real \| AmountMST'
        $filteredText | Should Match 'CreditCheck \| @Demo:CreditGroup \| Fields\(CreditLimit\)'
        $filteredText | Should Not Match 'OrderId \| String'

        # Bare token without wildcards must auto-wrap into *Credit*
        $bareFilteredText = (Invoke-XppMetadataView -Mode Schema -Element 'DemoOrderTable' -Type 'AxTable' -Filter 'Credit' -RefMetadata $ws.Ref -CustomMetadata $ws.Custom) -join "`n"
        $bareFilteredText | Should Match 'Fields \(1/4\):'
        $bareFilteredText | Should Match 'CreditLimit \| Real \| AmountMST'

        $enumText = (Invoke-XppMetadataView -Mode Schema -Element 'DemoOrderStatus' -Type 'AxEnum' -RefMetadata $ws.Ref -CustomMetadata $ws.Custom) -join "`n"
        $enumText | Should Match '0 \| Open \| @SYS1'
        $enumText | Should Match '1 \| Approved \| @SYS2'

        $edtText = (Invoke-XppMetadataView -Mode Schema -Element 'DemoOrderId' -Type 'AxEdt' -RefMetadata $ws.Ref -CustomMetadata $ws.Custom) -join "`n"
        $edtText | Should Match 'Type: String'
        $edtText | Should Match 'Extends = Num'
        $edtText | Should Match 'StringSize = 20'
    }

    It 'Methods reads XppMetadata signatures and attributes, filters with -Filter and -WrappableOnly, and falls back to SourceXML' {
        $allOut = Invoke-XppMetadataView -Mode Methods -Element 'DemoOrderTable' -Type 'AxTable' -RefMetadata $ws.Ref -CustomMetadata $ws.Custom
        $allText = $allOut -join "`n"

        $allText | Should Match 'Source: XppMetadata'
        $allText | Should Match '\[Public\] boolean validateWrite\(\) \[Attributes: Hookable\(false\)\]'
        $allText | Should Match '\[Protected\] boolean validateCreditInternal\(\) \[Attributes: Wrappable\(false\)\]'
        $allText | Should Match '\[Protected\] boolean validateReplaceable\(\) \[Attributes: Replaceable\]'
        $allText | Should Match '\[Public\] static DemoOrderTable find\(DemoOrderId _orderId, boolean _forUpdate = false\)'
        $allText | Should Match '\[Private\] boolean validatePrivateHelper\(\)'

        $wrapOut = Invoke-XppMetadataView -Mode Methods -Element 'DemoOrderTable' -Type 'AxTable' -Filter '*validate*' -WrappableOnly -RefMetadata $ws.Ref -CustomMetadata $ws.Custom
        $wrapText = $wrapOut -join "`n"

        $wrapText | Should Match 'validateWrite'
        $wrapText | Should Match 'validateReplaceable'
        $wrapText | Should Match 'validateFinalExplicitWrappable'
        $wrapText | Should Not Match 'validateCreditInternal'
        $wrapText | Should Not Match 'validateFinalBlocked'
        $wrapText | Should Not Match 'validatePrivateHelper'
        $wrapText | Should Not Match 'find\('

        # Static public methods are CoC-wrappable and retained under -WrappableOnly
        $staticWrapText = (Invoke-XppMetadataView -Mode Methods -Element 'DemoOrderTable' -Type 'AxTable' -WrappableOnly -RefMetadata $ws.Ref -CustomMetadata $ws.Custom) -join "`n"
        $staticWrapText | Should Match 'static DemoOrderTable find\('

        # Fallback to SourceXML when XppMetadata does not exist
        $fallbackText = (Invoke-XppMetadataView -Mode Methods -Element 'DemoHelper' -Type 'AxClass' -WrappableOnly -RefMetadata $ws.Ref -CustomMetadata $ws.Custom) -join "`n"
        $fallbackText | Should Match 'Source: SourceXML'
        $fallbackText | Should Match 'formatLabel'
        $fallbackText | Should Not Match 'computeTotal'
    }

    It 'Method extracts exact CDATA body, 1-based XML line range, Declaration, and rejects missing methods' {
        $out = Invoke-XppMetadataView -Mode Method -Element 'DemoOrderTable' -Type 'AxTable' -Member 'validateWrite' -RefMetadata $ws.Ref -CustomMetadata $ws.Custom
        $text = $out -join "`n"

        $text | Should Match 'Lines: (\d+)-(\d+)'
        $lineMatch = [regex]::Match($text, 'Lines: (\d+)-(\d+)')
        $startLine = [int]$lineMatch.Groups[1].Value
        $endLine = [int]$lineMatch.Groups[2].Value
        $rawLines = Get-Content -LiteralPath (Join-Path $ws.Ref 'SampleApp\Foundation\AxTable\DemoOrderTable.xml')
        $rawLines[$startLine - 1] | Should Match '<Method>'
        $rawLines[$endLine - 1] | Should Match '</Method>'

        $text | Should Match 'public boolean validateWrite\(\)'
        $text | Should Match 'checkFailed\("@SYS100"\)'
        $text | Should Not Match 'DemoOrderTable::find'

        $declText = (Invoke-XppMetadataView -Mode Method -Element 'DemoOrderTable' -Type 'AxTable' -Member 'Declaration' -RefMetadata $ws.Ref -CustomMetadata $ws.Custom) -join "`n"
        $declText | Should Match 'public class DemoOrderTable extends common'

        { Invoke-XppMetadataView -Mode Method -Element 'DemoOrderTable' -Type 'AxTable' -Member 'nonExistentMethod' -RefMetadata $ws.Ref -CustomMetadata $ws.Custom } | Should Throw "not found"
        { Invoke-XppMetadataView -Mode Method -Element 'DemoOrderTable' -Type 'AxTable' -RefMetadata $ws.Ref -CustomMetadata $ws.Custom } | Should Throw '-Member is required'
    }

    It 'Controls renders indented form tree with ancestor chain under -Filter and respects -MaxDepth' {
        $filteredOut = Invoke-XppMetadataView -Mode Controls -Element 'DemoOrderTable' -Type 'AxForm' -Filter '*Blocked*' -RefMetadata $ws.Ref -CustomMetadata $ws.Custom
        $filteredText = $filteredOut -join "`n"

        $filteredText | Should Match 'DemoOrderTable -> DemoOrderTable'
        $filteredText | Should Match 'CustTable -> CustTable \(JoinSource=DemoOrderTable, LinkType=OuterJoin\)'
        $filteredText | Should Match '(?m)^MainTab \[Tab\]'
        $filteredText | Should Match '(?m)^  GeneralTabPage \[TabPage\]'
        $filteredText | Should Match '(?m)^    CreditGroup \[Group\]'
        $filteredText | Should Match '(?m)^      CreditGroup_Blocked \[ComboBox\] \(CustTable\.Blocked\)  <-- match'
        $filteredText | Should Not Match 'OtherTabPage'
        $filteredText | Should Not Match 'CreditGroup_CreditLimit'

        $shallowOut = Invoke-XppMetadataView -Mode Controls -Element 'DemoOrderTable' -Type 'AxForm' -MaxDepth 2 -RefMetadata $ws.Ref -CustomMetadata $ws.Custom
        $shallowText = $shallowOut -join "`n"

        $shallowText | Should Match '(?m)^MainTab \[Tab\]'
        $shallowText | Should Match '(?m)^  GeneralTabPage \[TabPage\] \[\+1 nested\]'
        $shallowText | Should Not Match 'CreditGroup'
        $shallowText | Should Not Match 'CreditGroup_Blocked'
    }

    It 'Extensions discovers AxTableExtension and CoC classes across ref and custom metadata while excluding XppMetadata, bin, and AxIgnoreDiagnosticList' {
        $extOut = Invoke-XppMetadataView -Mode Extensions -Element 'DemoOrderTable' -RefMetadata $ws.Ref -CustomMetadata $ws.Custom
        $extText = $extOut -join "`n"

        $extText | Should Match '\[Ref\] SampleApp\\Foundation\\AxTableExtension\\DemoOrderTable\.Ref_Extension\.xml'
        $extText | Should Match '\[Custom\] CustomPkg\\CustomModel\\AxTableExtension\\DemoOrderTable\.myf_Extension\.xml'
        $extText | Should Match '\[Custom\] CustomPkg\\CustomModel\\AxClass\\DemoOrderTable_MYF_Extension\.xml'
        $extText | Should Not Match 'DecoyBin_Extension'
        $extText | Should Not Match 'DecoyMeta_Extension'
        $extText | Should Not Match 'Ignore_Extension'

        # Verify pure-PowerShell fallback matches the same CoC class when ripgrep is absent
        $fallbackText = (Find-XppExtensions -ElementName 'DemoOrderTable' -RefMetadata $ws.Ref -CustomMetadata $ws.Custom -ForceFallback) -join "`n"
        $fallbackText | Should Match '\[Custom\] CustomPkg\\CustomModel\\AxClass\\DemoOrderTable_MYF_Extension\.xml'
        $fallbackText | Should Not Match 'DecoyBin_Extension'
        $fallbackText | Should Not Match 'DecoyMeta_Extension'
    }

    It 'Format-BoundedOutput enforces MaxLines and MaxBytes caps with a clear Truncated footer and allows MaxLines override' {
        $manyLines = 1..200 | ForEach-Object { "Line $_ : " + ('A' * 40) }

        $capByLines = Format-BoundedOutput -Lines $manyLines -MaxLines 20 -MaxBytes 12288
        $capByLines.Count | Should Be 20
        $capByLines[-1] | Should Match '^Truncated: showing 19 of 200 lines \(\d+ bytes\) - re-run with -Filter or -MaxLines \d+\.$'

        $capByBytes = Format-BoundedOutput -Lines $manyLines -MaxLines 150 -MaxBytes 512
        $joined = $capByBytes -join [Environment]::NewLine
        ([System.Text.Encoding]::UTF8.GetByteCount($joined)) | Should BeLessThan 513
        $capByBytes[-1] | Should Match '^Truncated: showing \d+ of 200 lines \(\d+ bytes\) - re-run with -Filter or -MaxLines \d+\.$'

        # Override MaxLines to fit all 200 lines (with scaled byte budget)
        $untruncated = Format-BoundedOutput -Lines $manyLines -MaxLines 250 -MaxBytes 25000
        $untruncated.Count | Should Be 200
        $untruncated[-1] | Should Not Match '^Truncated:'
    }

    It 'Rejects path traversal and drive-rooted paths outside configured metadata roots' {
        { Resolve-XppElementFile -Element '..\Secret.xml' -RefMetadata $ws.Ref -CustomMetadata $ws.Custom } | Should Throw 'Path traversal'
        { Resolve-XppElementFile -Element 'SampleApp\..\..\Secret.xml' -RefMetadata $ws.Ref -CustomMetadata $ws.Custom } | Should Throw 'Path traversal'
        { Resolve-XppElementFile -Element 'DemoOrderTable' -Type '..\AxTable' -RefMetadata $ws.Ref -CustomMetadata $ws.Custom } | Should Throw 'Path traversal'

        $outsideFile = Join-Path $case 'Outside.xml'
        [System.IO.File]::WriteAllText($outsideFile, '<AxTable />')
        { Resolve-XppElementFile -Element $outsideFile -RefMetadata $ws.Ref -CustomMetadata $ws.Custom } | Should Throw 'outside configured metadata roots'
    }

    It 'Loads all XppMetadata modules cleanly, keeps Get-XppMetadataView.ps1 thin (< 300 lines), and supports CLI execution' {
        $libDir = Join-Path (Split-Path $scriptPath -Parent) 'lib\XppMetadata'
        $expectedModules = @(
            'Common.psm1',
            'Discovery.psm1',
            'SchemaView.psm1',
            'MethodView.psm1',
            'FormControlsView.psm1'
        )

        foreach ($modName in $expectedModules) {
            $modPath = Join-Path $libDir $modName
            (Test-Path -LiteralPath $modPath -PathType Leaf) | Should Be $true
            $loaded = Import-Module -Name $modPath -Force -DisableNameChecking -PassThru
            $loaded | Should Not BeNullOrEmpty
            $loaded.ExportedFunctions.Count | Should BeGreaterThan 0
        }

        $entrypointLines = @(Get-Content -LiteralPath $scriptPath)
        $entrypointLines.Count | Should BeLessThan 300

        $cliOutput = & pwsh -NoProfile -File $scriptPath -Mode Outline -Element 'DemoOrderTable' -Type 'AxTable' -RefMetadata $ws.Ref -CustomMetadata $ws.Custom
        $LASTEXITCODE | Should Be 0
        ($cliOutput -join "`n") | Should Match 'Element: DemoOrderTable \(AxTable\)'
    }
}
