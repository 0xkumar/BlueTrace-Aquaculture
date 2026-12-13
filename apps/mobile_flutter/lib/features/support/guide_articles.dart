class GuideSection {
  const GuideSection(this.heading, this.body);
  final String heading;
  final String body;
}

class GuideArticle {
  const GuideArticle({
    required this.id,
    required this.title,
    required this.summary,
    required this.category,
    required this.sections,
    required this.source,
    required this.sourceUrl,
    this.extraSource,
    this.extraSourceUrl,
  });

  final String id, title, summary, category, source, sourceUrl;
  final String? extraSource, extraSourceUrl;
  final List<GuideSection> sections;
}

const guideArticles = <GuideArticle>[
  GuideArticle(
    id: 'pond-preparation',
    title: 'Prepare the pond before stocking',
    summary:
        'A simple plan for the pond bottom, intake water and crop records.',
    category: 'Pond preparation',
    sections: [
      GuideSection(
        'Start with the previous crop',
        'Review the previous crop’s health, water and harvest records. Inspect the pond bottom and remove accumulated sludge where needed. Keep removed waste away from the pond and its water source.',
      ),
      GuideSection(
        'Check the pond and incoming water',
        'Inspect embankments, drains and screens before filling. Test the soil and water, then record the results. Screen incoming water to reduce the entry of unwanted animals.',
      ),
      GuideSection(
        'Choose treatments from test results',
        'A treatment that suited another pond may be unsuitable here. Review the current water and soil results, product label and local expert advice before deciding on any lime, disinfectant or other chemical.',
      ),
    ],
    source: 'FAO · Shrimp culture: Pond preparation',
    sourceUrl: 'https://www.fao.org/4/ac210e/AC210E06.htm',
    extraSource: 'FAO · Better shrimp management practices',
    extraSourceUrl: 'https://www.fao.org/4/a0874e/a0874e06.pdf',
  ),
  GuideArticle(
    id: 'daily-water-checks',
    title: 'Make daily water checks useful',
    summary: 'Watch trends in oxygen, temperature, pH and shrimp behaviour.',
    category: 'Water quality',
    sections: [
      GuideSection(
        'Look early and record consistently',
        'Observe the pond and shrimp early each morning. Measure dissolved oxygen, then record pH, temperature and salinity at consistent times. Trends are easier to interpret when readings are taken the same way each day.',
      ),
      GuideSection(
        'Connect readings to behaviour',
        'Note changes in feeding, swimming, water colour and pond-bottom condition alongside the measurements. Check aeration, inlet screens and drainage during the same walk around the pond.',
      ),
      GuideSection(
        'Investigate sudden changes',
        'A single reading is only part of the picture. If a value changes sharply or shrimp behave unusually, repeat the measurement and compare it with recent records before choosing a response.',
      ),
    ],
    source: 'FAO · Shrimp culture: Routine pond management',
    sourceUrl: 'https://www.fao.org/4/AC210E/AC210E08.htm',
  ),
  GuideArticle(
    id: 'feed-tray-signals',
    title: 'Read the feeding trays',
    summary: 'Use leftover feed, growth and water conditions together.',
    category: 'Feed and growth',
    sections: [
      GuideSection(
        'Check what was actually eaten',
        'Inspect feeding trays at the same point in your feeding routine. Record the amount offered and what remains. Keep the trays clean so old feed does not confuse the next check.',
      ),
      GuideSection(
        'Use more than one signal',
        'Leftover feed may reflect the ration, but it can also follow low oxygen, rain, moulting or a health problem. Compare tray results with recent growth samples, water readings and shrimp behaviour.',
      ),
      GuideSection(
        'Adjust and keep a record',
        'Change the ration only after checking the wider picture, and note why it changed. This makes feed use and feed conversion easier to review over the crop.',
      ),
    ],
    source: 'FAO · On-farm feeding and feed management in aquaculture',
    sourceUrl: 'https://www.fao.org/fishery/docs/CDrom/T583/root/11.pdf',
  ),
  GuideArticle(
    id: 'unusual-shrimp-behaviour',
    title: 'When shrimp look unwell',
    summary: 'Record early signs and get a diagnosis before treatment.',
    category: 'Health and biosecurity',
    sections: [
      GuideSection(
        'Notice the first change',
        'Reduced feeding, lethargy or unexpected deaths deserve prompt attention. Record when the change began, which ponds are affected, and the latest water and feed observations.',
      ),
      GuideSection(
        'Limit movement between ponds',
        'Keep equipment and handling practices from carrying pond water or animals between affected and unaffected ponds. Ask the expert team or a qualified aquatic animal health professional how to collect samples for diagnosis.',
      ),
      GuideSection(
        'Act on a confirmed cause',
        'Similar signs can have different causes. Avoid selecting a chemical or medicine from appearance alone; use test results and local professional guidance for the next step.',
      ),
    ],
    source: 'FAO · Penaeus vannamei: Diseases and control measures',
    sourceUrl:
        'https://www.fao.org/fishery/docs/CDrom/aquaculture/I1129m/file/en/en_whitelegshrimp.htm',
  ),
];
