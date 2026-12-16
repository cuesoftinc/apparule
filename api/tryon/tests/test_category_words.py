from __future__ import annotations

import pytest

from worker.category import category_in

# Real staging captions (as the worker sees them: the first line, 80 characters at most) in English, French, Italian, Arabic, Korean and Japanese, and written ones for
# Portuguese and Swahili, which no staging post is in yet. Each says what the words alone may decide: "top", "bottom", or None: the picture decides.
# A caption that lists several pieces, names a dress, a gown, a set or a suit, or is only ambiguous is None: the words must not guess.
CAPTIONS = [
    ("Aso-oke jacket over a plain white shirt. A little tradition for a Sunday that n…", None),
    ("나일론 카고 팬츠, 와이드핏, 발목에서 줄일 수 있어요. 지하철에서 앉을 때도 편해요. 진짜로요.", "bottom"),
    ("كندورة بخامة قطن مصري، تطريز خفيف عند الياقة. تفصيل خاص لصاحب المحل في ديرة.", None),
    ("A bridal suit, because not every bride wants a gown. Ivory crepe jacket, wide-l…", None),
    ("藍染めの羽織、裏地は西陣の古い帯から。着物の袖を再解釈しました。洋服の上に気軽に羽織れます。", None),
    ("오버사이즈 셔츠, 옷감은 두꺼운 면. 단추는 하나씩 손으로 달았어요. 단순한데 단순하지 않아요.", "top"),
    ("Street set: cropped bomber in shweshwe-patch nylon and cargo trousers. Lekker f…", None),
    ("Ensemble en wax : jupe longue et haut ajusté. Le motif est un classique de Daka…", None),
    ("A-line lace gown with cathedral veil, finished for a Peckham-to-Lagos double we…", None),
    ("Short kente dress, for brunch and the beach. Light gold, a little shimmer, and…", None),
    ("عباية سهرة بتفاصيل كريستال على الأطراف. للأعراس والمناسبات الكبيرة. نصنعها خلال…", None),
    ("Charcoal wool suit for a Nairobi lawyer who said she wanted to look like she ru…", None),
    ("High-waist trousers in a stretch wool, a side zip, and pockets that are actuall…", "bottom"),
    ("Cargo set season. Six pockets, adjustable hem, nylon that does not make noise w…", None),
    ("오버사이즈 코치 재킷, 3레이어 나일론, 방수 지퍼. 성수동 골목에서 찍었어요. 이번 시즌은 조용하게, 그러나 확실하게.", "top"),
    ("夜のためのドレス。黒いシルクに金糸の波模様。形は洋服、心は着物。", None),
    ("Robe de cocktail pour un mariage à Bordeaux. Crêpe rose pâle, manches ballon, c…", None),
    ("Smoking grigio perla per uno sposo di Como. Revers a scialle, pantalone con ban…", None),
    ("Shirt dress in poplin with a kanga trim on the cuffs. Wear it open as a duster…", None),
    ("طقم العيد: قفطان حرير مع سروال واسع، بتطريز يدوي ذهبي خفيف. كل عام نبدأ التحضير…", None),
    ("Varsity jacket, wool body and leather sleeves, our crest on the chest. Boys fro…", "top"),
    ("Kaftan en lin lavé avec broderie sur les épaules. Pour les week-ends au bord de…", None),
    ("Mother-of-the-bride, finished in emerald. A fitted jacket, a long skirt, and a…", None),
    ("Statement red gown for a premiere. A deep V, a train, and a fitted waist. Short…", None),
    ("Reception dress, emerald satin, sweetheart neckline, full skirt that is easy to…", None),
    ("Patchwork denim jacket made from four old pairs of jeans and one adire offcut.…", None),
    ("Modest jumpsuit, wide leg, long sleeve, a belt you can leave or take. For the w…", None),
    ("Il banco di lavoro. Forbici di legno e ferro, gesso, un metro di stoffa. Questi…", None),
    ("Aso-ebi for a London-Lagos wedding, 8 bridesmaids across 4 time zones. Measurem…", None),
    ("레이어드의 법칙: 길이가 다른 세 장을 겹쳐 입기. 이번엔 셔츠, 니트 베스트, 롱 코트. 서울의 11월엔 이게 맞아요.", None),
    ("Kente shirt for the office. A single strip of woven kente at the placket and cu…", "top"),
    ("Bogolan et soie : une jupe longue avec un haut de soie crème. Le bogolan vient…", None),
    ("Drop 14: adire hoodie, 480gsm cotton, indigo dye done in Abeokuta by hand. Only…", "top"),
    ("Giacca in lino sfoderata, spalla naturale. Per l'estate al lago o per un matrim…", "top"),
    ("Three tees, one pack. Oversized fit, 260gsm, a little print on the back that sa…", None),
    ("Ankara co-ord for the dance floor. The trousers are wide enough to make a scene…", None),
    ("Oversized coach jacket in charcoal nylon, lined, with room for a hoodie underne…", None),
    ("Offcuts become bags. Small aso-oke clutches from the cloth left from the weddin…", None),
    ("Midnight gown in satin crepe with a cutout back, made for the Safari Rally gala…", None),
    ("Ensemble couple en wax : chemise et robe assortis. Pour les mariés, pour les am…", None),
    ("طقم كتان بسيط: قميص طويل وبنطال واسع بلون الأوف وايت. يصلح للمنزل أو للرحلة. ال…", None),
    ("Blazer lined with vintage kanga. Wear it plain from the outside, and the lining…", "top"),
    ("Cappotto in cashmere doppio petto, color cammello. Un cappotto è una promessa:…", "top"),
    ("수작업 니트 카디건, 소매가 길어서 손을 반쯤 덮어요. 가을의 서울은 이 정도가 딱 좋아요.", None),
    ("Denim, patched with shweshwe and wax offcuts. Every piece is a one-off and ever…", None),
    ("Gilet in tweed di Harris con fodera in seta. Un pezzo piccolo che cambia tutto…", "top"),
    ("Ensemble veste et pantalon en wax. La veste est croisée, le pantalon taille hau…", None),
    ("シルクのジャケット、袖は七分、衿は小さな立ち襟。ヴィンテージの反物から一着ずつ。同じ柄は二つとありません。", "top"),
    ("Pleated skirt and long tunic, a two-piece that goes from the boardroom to Frida…", None),
    # written, for the languages and the traps no staging post covers
    ("Camisa de linho, manga curta, para o escritório", "top"),
    ("Calça de alfaiataria, cintura alta, lã fria", "bottom"),
    ("Vestido midi em wax para casamento", None),
    ("Conjunto de saia e blusa em capulana", None),
    ("Shati la kitenge kwa ofisi, mikono mirefu", "top"),
    ("Suruali ya kitenge, mguu mpana", "bottom"),
    ("Gauni fupi la kitenge kwa harusi", None),
    ("Koti la sufu jeusi kwa baridi ya Nairobi", "top"),
    ("Short-sleeve shirt in white poplin", "top"),
    ("A set of three tees, oversized", None),
    ("Suit yourself: a linen blazer, unlined", None),
    ("Skirt suit in navy wool", None),
    ("Linen shorts, high waist", "bottom"),
    ("Shorts and a shirt, a summer co-ord", None),
    ("Pantalon large en lin, ceinture élastique", "bottom"),
    ("Chemise en wax pour homme, coupe droite", "top"),
    ("Short notice? A jacket in three days", "top"),
    ("Long coat, short collar, warm", "top"),
]


def test_there_are_enough_real_captions_in_every_language():
    assert len(CAPTIONS) >= 30
    scripts = {"ko": "나", "ja": "の", "ar": "ع", "fr": "é", "it": " di "}
    for tag, mark in scripts.items():
        assert any(mark in c for c, _ in CAPTIONS), tag


@pytest.mark.parametrize(("caption", "expected"), CAPTIONS)
def test_a_caption_names_a_category_only_when_it_is_unambiguous(caption, expected):
    assert category_in(caption) == expected
