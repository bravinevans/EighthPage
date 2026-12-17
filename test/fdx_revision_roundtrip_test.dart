import 'package:flutter_test/flutter_test.dart';
import 'package:eighthpage/codecs/fdx_codec.dart';
import 'package:eighthpage/models/screenplay_document.dart';
import 'package:eighthpage/models/screenplay_element.dart';
import 'package:eighthpage/models/title_page_metadata.dart';
import 'package:eighthpage/pagination/wga_paginator.dart';
import 'package:eighthpage/services/production_tools_service.dart';

void main() {
  group('FdxCodec revisions and locking round-trip', () {
    test('preserves revision header, colors, partial line marks, scene numbers, and locks', () {
      const longDialogue =
          'Twelve minutes late. If he does not cross the tollbooth before midnight, we lose the courier and every backup route.';
      const doc = ScreenplayDocument(
        id: 'rt_1',
        titlePage: TitlePageMetadata(
          title: 'THE MIDNIGHT COURIER',
          author: 'Bravin Evans',
        ),
        activeRevisionKey: 'blue',
        revisionDate: '12/17/26',
        lockedPageAnchors: {'el_0': '1', 'el_2': '1'},
        elements: [
          ScreenplayElement(
            id: 'el_0',
            type: ScreenplayElementType.sceneHeading,
            text: 'INT. EXPRESSWAY TOLLBOOTH - NIGHT',
            sceneNumber: '12A',
          ),
          ScreenplayElement(
            id: 'el_1',
            type: ScreenplayElementType.character,
            text: 'KIP',
          ),
          ScreenplayElement(
            id: 'el_2',
            type: ScreenplayElementType.dialogue,
            text: longDialogue,
            revisionColorKey: 'blue',
            revisedLines: {1},
          ),
          ScreenplayElement(
            id: 'el_3',
            type: ScreenplayElementType.character,
            text: 'AMINA (V.O.)',
            isDualDialogue: true,
          ),
          ScreenplayElement(
            id: 'el_4',
            type: ScreenplayElementType.dialogue,
            text: 'He is past Westlands. Keep the engine running.',
            revisionColorKey: 'pink',
            revisedLines: {0},
          ),
        ],
      );

      final xml = FdxCodec.encode(doc);
      expect(xml, contains('<Revisions'));
      expect(xml, contains('RevisionMode="Yes"'));
      expect(xml, contains('Number="12A"'));
      expect(xml, contains('Color="#6060A5A5FAFA"'));
      expect(xml, contains('Name="Blue Rev. (12/17/26)"'));
      expect(xml, contains('RevisionID="'));
      expect(xml, contains('<?eighthpage-state '));

      final decoded = FdxCodec.decode(id: 'rt_2', rawXml: xml);
      expect(decoded.activeRevisionKey, 'blue');
      expect(decoded.revisionDate, '12/17/26');
      expect(decoded.lockedPageAnchors, {'el_0': '1', 'el_2': '1'});
      expect(decoded.elements[0].sceneNumber, '12A');
      expect(decoded.elements[2].revisionColorKey, 'blue');
      expect(decoded.elements[2].revisedLines, {1});
      expect(decoded.elements[3].isDualDialogue, isTrue);
      expect(decoded.elements[4].revisionColorKey, 'pink');
      expect(decoded.elements[4].revisedLines, {0});

      final editedXml = xml.replaceFirst('Twelve minutes', 'Fifteen minutes');
      final afterFdEdit = FdxCodec.decode(id: 'rt_3', rawXml: editedXml);
      expect(afterFdEdit.lockedPageAnchors.containsKey('el_2'), isFalse);
      expect(afterFdEdit.elements[2].revisionColorKey, 'blue');
      final editedText = afterFdEdit.elements[2].text;
      final expectedLines = WgaPaginator.wrapText(
        editedText,
        WgaPaginator.maxCharsForType(
          ScreenplayElementType.dialogue,
          compactColumn: true,
          text: editedText,
        ),
      ).length;
      expect(expectedLines, greaterThan(1));
      expect(afterFdEdit.elements[2].revisedLines.length, expectedLines);
    });

    test('imports external Final Draft revisions with wrapped line marks and hex fallback', () {
      const longLine =
          'Two black vans just turned onto the service road below the relay tower and they are scanning every frequency.';
      const dualLine =
          'Drop the decoy bag into the drum right now before they spot the sedan headlights.';
      const rawFdXml = '''<?xml version="1.0" encoding="UTF-8"?>
<FinalDraft DocumentType="Script" Template="No" Version="5">
  <Content>
    <Paragraph Type="Scene Heading" Number="14A"><Text>EXT. RELAY TOWER - NIGHT</Text></Paragraph>
    <Paragraph Type="Scene Heading" Number="15"><Text>15 OMITTED</Text></Paragraph>
    <Paragraph Type="Action">
      <Text>Cold rain hits the racks. </Text>
      <Text RevisionID="1">LEDs flicker blue.</Text>
    </Paragraph>
    <Paragraph Type="Character"><Text>AMINA</Text></Paragraph>
    <Paragraph Type="Dialogue"><Text RevisionID="2">$longLine</Text></Paragraph>
    <Paragraph Type="Action"><Text RevisionID="3">Custom director pass note.</Text></Paragraph>
    <Paragraph>
      <DualDialogue>
        <Paragraph Type="Character"><Text>KIP</Text></Paragraph>
        <Paragraph Type="Dialogue"><Text>Moving now.</Text></Paragraph>
        <Paragraph Type="Character"><Text>WARDEN</Text></Paragraph>
        <Paragraph Type="Dialogue"><Text RevisionID="1">$dualLine</Text></Paragraph>
      </DualDialogue>
    </Paragraph>
  </Content>
  <Revisions ActiveSet="2" RevisionMode="Yes">
    <Revision ID="1" Name="Blue Rev." Color="#00000000FFFF"/>
    <Revision ID="2" Name="2nd Pink Rev. (12/17/26)" Color="#FFFF8080C0C0"/>
    <Revision ID="3" Name="Director Pass" Color="#FFFF20205050"/>
  </Revisions>
</FinalDraft>''';

      final decoded = FdxCodec.decode(id: 'ext_1', rawXml: rawFdXml);
      expect(decoded.activeRevisionKey, 'secondPink');
      expect(decoded.revisionDate, '12/17/26');
      expect(decoded.elements[0].sceneNumber, '14A');
      expect(decoded.elements[1].sceneNumber, '15');
      expect(decoded.elements[2].revisionColorKey, 'blue');
      expect(decoded.elements[4].revisionColorKey, 'secondPink');

      final expectedDialogueLines = WgaPaginator.wrapText(
        longLine,
        WgaPaginator.maxCharsForType(
          ScreenplayElementType.dialogue,
          compactColumn: false,
          text: longLine,
        ),
      ).length;
      expect(expectedDialogueLines, greaterThan(1));
      expect(decoded.elements[4].revisedLines.length, expectedDialogueLines);

      expect(decoded.elements[5].revisionColorKey, isNotNull);
      expect(decoded.elements[5].revisionColorKey, isNot('white'));
      expect(
        WgaRevisionColor.fromStorageKey(decoded.elements[5].revisionColorKey),
        isNot(WgaRevisionColor.white),
      );

      expect(decoded.elements[8].isDualDialogue, isTrue);
      final expectedDualLines = WgaPaginator.wrapText(
        dualLine,
        WgaPaginator.maxCharsForType(
          ScreenplayElementType.dialogue,
          compactColumn: true,
          text: dualLine,
        ),
      ).length;
      expect(decoded.elements[9].revisionColorKey, 'blue');
      expect(decoded.elements[9].revisedLines.length, expectedDualLines);
    });

    test('keeps historical marks when RevisionMode is No', () {
      const rawFdXml = '''<?xml version="1.0" encoding="UTF-8"?>
<FinalDraft DocumentType="Script" Template="No" Version="5">
  <Content>
    <Paragraph Type="Action"><Text RevisionID="1">Historical blue edit.</Text></Paragraph>
  </Content>
  <Revisions ActiveSet="1" RevisionMode="No">
    <Revision ID="1" Name="Blue Rev. (12/17/26)" Color="#6060A5A5FAFA"/>
  </Revisions>
</FinalDraft>''';

      final decoded = FdxCodec.decode(id: 'off_1', rawXml: rawFdXml);
      expect(decoded.activeRevisionKey, 'white');
      expect(decoded.elements[0].revisionColorKey, 'blue');
      expect(decoded.elements[0].revisedLines, {0});
    });
  });
}
