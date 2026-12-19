enum BlogCategory {
  diseases('Diseases', 'diseases'),
  cultivation('Cultivation', 'cultivation'),
  pondPreparation('Pond Preparation', 'pond-preparation'),
  communityNews('Community News', 'community-news'),
  farmersStories('Farmers Stories', 'farmers-stories');

  const BlogCategory(this.label, this.slug);
  final String label, slug;

  static BlogCategory? fromSlug(String? slug) =>
      values.where((category) => category.slug == slug).firstOrNull;
}

class BlogSection {
  const BlogSection(this.heading, this.body);
  final String heading, body;
}

class BlogSource {
  const BlogSource(this.label, this.url);
  final String label, url;
}

class CultivationBlog {
  const CultivationBlog({
    required this.id,
    required this.title,
    required this.cardTitle,
    required this.category,
    required this.image,
    required this.imageDescription,
    required this.introduction,
    required this.sections,
    required this.sources,
  });

  final String id, title, cardTitle, image, imageDescription, introduction;
  final BlogCategory category;
  final List<BlogSection> sections;
  final List<BlogSource> sources;
  String get author => 'BlueTrace';
  String get publishedDate => '14 December 2026';

  String get shareText => [
    title,
    '$author · $publishedDate',
    category.label,
    introduction,
    for (final section in sections) '${section.heading}\n${section.body}',
    'Sources',
    for (final source in sources) '${source.label}\n${source.url}',
  ].join('\n\n');
}

CultivationBlog? blogById(String id) =>
    cultivationBlogs.where((blog) => blog.id == id).firstOrNull;

List<CultivationBlog> blogsInCategory(BlogCategory? category) => [
  for (final blog in cultivationBlogs)
    if (category == null || blog.category == category) blog,
];

List<CultivationBlog> relatedBlogs(CultivationBlog article) {
  final others = cultivationBlogs.where((blog) => blog.id != article.id);
  return [
    ...others.where((blog) => blog.category == article.category),
    ...others.where((blog) => blog.category != article.category),
  ].take(3).toList(growable: false);
}

const cultivationBlogs = <CultivationBlog>[
  CultivationBlog(
    id: 'white-spot-disease',
    title: 'White Spot Disease: Signs & Prevention',
    cardTitle: 'White Spot Disease',
    category: BlogCategory.diseases,
    image: 'assets/images/blog-white-spot.png',
    imageDescription: 'Illustration of a translucent shrimp shell with spots',
    introduction:
        'Learn about white spot disease, the signs to watch for, and why laboratory testing matters.',
    sections: [
      BlogSection(
        'Overview',
        'White spot disease is caused by white spot syndrome virus (WSSV). Infection can affect farmed shrimp and may spread through infected animals, contaminated water and equipment.',
      ),
      BlogSection(
        'Signs to watch for',
        'Watch for reduced feeding, lethargy, unusual swimming or shrimp gathering at pond edges. White shell spots may occur, but other conditions can also cause them. Some infected shrimp have no obvious spots.',
      ),
      BlogSection(
        'Confirmation and next steps',
        'Appearance alone cannot confirm WSSV. Contact an aquatic animal health professional promptly if feeding changes or unexpected deaths occur. Ask a diagnostic laboratory how to collect and transport samples for appropriate testing.',
      ),
      BlogSection(
        'Prevention',
        'Use screened seed and biosecure water, and reduce movement of animals, water and equipment between ponds. Keep pond observations and recent water readings available for the investigation. Choose the response with a qualified professional rather than selecting a treatment from a photograph.',
      ),
    ],
    sources: [
      BlogSource(
        'WOAH · Infection with white spot syndrome virus',
        'https://www.woah.org/fileadmin/Home/eng/Health_standards/aahm/current/2.2.08_WSSV.pdf',
      ),
    ],
  ),
  CultivationBlog(
    id: 'vibrio-infection',
    title: 'Vibrio Infection: Understanding the Warning Signs',
    cardTitle: 'Vibrio infection',
    category: BlogCategory.diseases,
    image: 'assets/images/blog-vibrio.png',
    imageDescription: 'Illustration of a shrimp being examined by hand',
    introduction:
        'Vibrio infections are bacterial conditions. Learn why pond conditions, observations and a confirmed diagnosis belong together.',
    sections: [
      BlogSection(
        'Overview',
        'Vibriosis refers to infections associated with Vibrio bacteria. Different species and strains cause different problems; a Vibrio infection is not a virus. Stressed shrimp can be more susceptible.',
      ),
      BlogSection(
        'Signs and confirmation',
        'Reduced appetite, altered behaviour and shell lesions can occur, but the signs vary with the infection. Some strains cause luminescence. A photograph or a single pond observation cannot identify the cause; laboratory investigation may include bacterial culture and tissue examination.',
      ),
      BlogSection(
        'What to do next',
        'Record the affected ponds, feeding changes and recent water observations. Ask an aquatic animal health professional about sampling and diagnosis. Do not assume that every bacterial finding needs the same medicine.',
      ),
      BlogSection(
        'Pond management',
        'Maintain water quality and a suitable feeding programme. Check shrimp and pond conditions routinely, and reduce avoidable stress from overcrowding, handling and sudden environmental changes. Investigate underlying husbandry problems alongside the infection.',
      ),
    ],
    sources: [
      BlogSource(
        'Fisheries and Oceans Canada · Vibrio disease of cultured shrimp',
        'https://www.dfo-mpo.gc.ca/science/aah-saa/diseases-maladies/vibriosp-eng.html',
      ),
    ],
  ),
  CultivationBlog(
    id: 'ehp',
    title: 'EHP: Understanding Slow and Uneven Growth',
    cardTitle: 'EHP',
    category: BlogCategory.diseases,
    image: 'assets/images/blog-ehp.png',
    imageDescription: 'Illustration of two different-sized shrimp on a palm',
    introduction:
        'EHP is a microsporidian infection associated with poor shrimp growth. Size differences alone do not establish the cause.',
    sections: [
      BlogSection(
        'Overview',
        'EHP is a microsporidian parasite that affects the hepatopancreas. It is commonly described as Enterocytozoon hepatopenaei; current ICAR-CIBA material also uses the name Ecytonucleospora hepatopenaei.',
      ),
      BlogSection(
        'Growth and confirmation',
        'Poor growth and increased size variation can prompt an investigation. They are not specific proof of EHP. A laboratory can advise on suitable samples and testing, including PCR.',
      ),
      BlogSection(
        'Reduce opportunities for spread',
        'Review seed screening, pond preparation and farm biosecurity with a qualified professional. Keep equipment and handling practices from carrying material between ponds. Record growth samples consistently so changes can be reviewed over time.',
      ),
      BlogSection(
        'Plan the next step',
        'Do not infer infection from this illustration or from size differences alone. Discuss laboratory results and the pond’s recent management history with an aquatic animal health professional before choosing a response.',
      ),
    ],
    sources: [
      BlogSource(
        'ICAR-CIBA · EHP management advisory',
        'https://www.ciba.res.in/wp-content/uploads/2019/04/2016-ehp_advisory-ciba-e-pub-29.pdf',
      ),
      BlogSource(
        'ICAR-CIBA · EHP and shrimp susceptibility',
        'https://www.ciba.res.in/page/susceptibility-of-five-penaeid-shrimp-species-to-experimental-infection-with-ecytonucleospora-hepatopenaei/',
      ),
    ],
  ),
  CultivationBlog(
    id: 'pond-preparation',
    title: 'Preparing Your Pond Before Stocking',
    cardTitle: 'Preparing Your Pond Before Stocking',
    category: BlogCategory.pondPreparation,
    image: 'assets/images/pond-detail-hero.webp',
    imageDescription: 'Shrimp cultivation pond',
    introduction:
        'Start the crop with a clear plan for the pond bottom, incoming water and preparation records.',
    sections: [
      BlogSection(
        'Review the previous crop',
        'Look back at the last crop’s water, health and harvest records. Inspect the pond bottom and accumulated organic material before deciding what preparation is needed.',
      ),
      BlogSection(
        'Inspect and test',
        'Check embankments, drains and water-entry screens. Soil testing can help identify acidity and guide preparation, particularly in a new or problematic pond. Keep the results with the pond’s records.',
      ),
      BlogSection(
        'Prepare for your pond',
        'Base liming and other treatment decisions on the soil, water, culture system and local professional advice. A dose that suited another pond may not suit yours. Avoid copying chemical quantities without checking the conditions and product instructions.',
      ),
      BlogSection(
        'Before stocking',
        'Review the preparation work, water condition and inlet protection before seed arrives. Record what was done and when, so the crop has a useful starting history.',
      ),
    ],
    sources: [
      BlogSource(
        'FAO · Shrimp culture: Pond preparation',
        'https://www.fao.org/4/ac210e/AC210E06.htm',
      ),
    ],
  ),
  CultivationBlog(
    id: 'daily-pond-checks',
    title: 'Daily Pond Checks for Shrimp Farmers',
    cardTitle: 'Daily Pond Checks',
    category: BlogCategory.cultivation,
    image: 'assets/images/pond-detail-hero.webp',
    imageDescription: 'Shrimp cultivation pond',
    introduction:
        'A consistent morning round connects water observations, shrimp behaviour, feeding and pond maintenance.',
    sections: [
      BlogSection(
        'Start with the morning round',
        'Check the pond each morning. Early morning is especially important for observing oxygen conditions. Record the water measurements, time and unusual observations so you can compare them with recent days.',
      ),
      BlogSection(
        'Look at the shrimp and feed',
        'Observe feeding and swimming behaviour. Inspect feeding trays and investigate uneaten feed rather than treating one tray result as the whole explanation. Compare it with the water readings and recent pond changes.',
      ),
      BlogSection(
        'Walk the pond',
        'Inspect embankments, water supply and drainage. Look for damaged screens and unwanted animals. Note any maintenance needed during the same round.',
      ),
      BlogSection(
        'Use the record',
        'Keep measurements and observations together. A sudden change deserves a repeat check and a review of recent conditions. Ask a qualified professional for help when shrimp behave unusually or unexplained deaths occur.',
      ),
    ],
    sources: [
      BlogSource(
        'FAO · Shrimp culture: Routine pond management',
        'https://www.fao.org/4/AC210E/AC210E08.htm',
      ),
    ],
  ),
];
