import '../../core/widgets/session_draft.dart';
import '../../core/widgets/aqua_dropdown.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../app/theme.dart';
import '../../core/domain/blind_feed.dart';
import '../../core/domain/feeding_chart.dart';
import '../../core/models/models.dart';
import '../../core/widgets/page_navigation.dart';
import '../../core/widgets/form_control_design.dart';

enum CalculatorTool {
  feed,
  blindFeed,
  survival,
  biomass,
  density,
  productAmount,
}

enum ProductType { liquid, solid }

const _calculatorBrand = AquaColors.brand;
const _calculatorSoft = AquaColors.brandSoft;
const _calculatorInk = AquaColors.ink;
const _calculatorLine = AquaColors.line;
const _calculatorInputLine = AquaColors.inputLine;
const _calculatorMuted = AquaColors.muted;

const _titles = [
  'Feed Calculator',
  'Blind Feed Calculator',
  'Survival Calculator',
  'Biomass Calculator',
  'Stocking Density Calculator',
  'Product Dosage Calculator',
];
const _tabTitles = [
  'Feed',
  'Blind Feed',
  'Survival',
  'Biomass',
  'Stocking Density',
  'Product Dosage',
];
const _descriptions = [
  'Plan your daily feed',
  'Daily feed from stocking through DOC 35',
  'Estimate shrimp remaining',
  'Know your pond biomass',
  'Check shrimp per m² or m³',
  'Calculate a pond treatment dose',
];
const _icons = [
  Icons.restaurant_rounded,
  Icons.calendar_month_outlined,
  Icons.bubble_chart_rounded,
  Icons.monitor_weight_rounded,
  Icons.grid_view_rounded,
  Icons.science_outlined,
];

class _CalculatorPage extends StatelessWidget {
  const _CalculatorPage({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    return Theme(
      data: base.copyWith(
        textTheme: base.textTheme.apply(
          bodyColor: _calculatorInk,
          displayColor: _calculatorInk,
        ),
        colorScheme: base.colorScheme.copyWith(
          primary: _calculatorBrand,
          secondary: _calculatorBrand,
          primaryContainer: _calculatorSoft,
          secondaryContainer: _calculatorSoft,
          onPrimaryContainer: _calculatorInk,
          onSecondaryContainer: _calculatorInk,
          onSurface: _calculatorInk,
          onSurfaceVariant: _calculatorMuted,
          outline: _calculatorInputLine,
          outlineVariant: _calculatorLine,
        ),
        inputDecorationTheme: base.inputDecorationTheme.copyWith(
          labelStyle: const TextStyle(
            color: _calculatorInk,
            fontWeight: FontWeight.w600,
          ),
          hintStyle: const TextStyle(color: _calculatorMuted),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: _calculatorBrand, width: 2),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: base.filledButtonTheme.style?.copyWith(
            backgroundColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.disabled)
                  ? null
                  : _calculatorBrand,
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: base.outlinedButtonTheme.style?.copyWith(
            foregroundColor: const WidgetStatePropertyAll(_calculatorBrand),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(foregroundColor: _calculatorBrand),
        ),
      ),
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          leading: pageBackButton(context),
          title: const Text(
            'Calculators',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          ),
          toolbarHeight: 64,
          backgroundColor: _calculatorBrand,
          foregroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          systemOverlayStyle: const SystemUiOverlayStyle(
            statusBarColor: _calculatorBrand,
            statusBarIconBrightness: Brightness.light,
            statusBarBrightness: Brightness.dark,
          ),
        ),
        body: SafeArea(child: child),
      ),
    );
  }
}

class FarmerCalculatorScreen extends StatelessWidget {
  const FarmerCalculatorScreen({super.key});

  @override
  Widget build(BuildContext context) => _CalculatorPage(
    child: ListView(
      key: const ValueKey('calculator-menu'),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
      children: [
        for (final tool in CalculatorTool.values) ...[
          _CalculatorOption(
            tool: tool,
            onTap: () => context.push('/farmer/calculator/${tool.name}'),
          ),
          if (tool != CalculatorTool.values.last) const SizedBox(height: 10),
        ],
      ],
    ),
  );
}

class _CalculatorOption extends StatelessWidget {
  const _CalculatorOption({required this.tool, required this.onTap});
  final CalculatorTool tool;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    key: ValueKey('calculator-tool-${tool.name}'),
    color: _calculatorSoft,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: const BorderSide(color: _calculatorLine),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                _icons[tool.index],
                color: _calculatorBrand,
                size: 23,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                _titles[tool.index],
                style: const TextStyle(
                  color: _calculatorInk,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  height: 1.3,
                ),
              ),
            ),
            const SizedBox(width: 8),
            const Icon(Icons.chevron_right_rounded, color: _calculatorBrand),
          ],
        ),
      ),
    ),
  );
}

class _ProductAmountGuide extends StatelessWidget {
  const _ProductAmountGuide({required this.productType});

  final ProductType productType;

  @override
  Widget build(BuildContext context) {
    final unit = productType == ProductType.liquid ? 'L' : 'kg';
    return Padding(
      key: const ValueKey('calculator-product-guide'),
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Product Usage Amount',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 10),
          const Text(
            'Accurate product amount is needed to deliver the product according '
            'to the desired results. Calculating the dosage correctly is very '
            'important because too little dosage may be ineffective, while too '
            'much dosage may interfere with water quality.',
            style: TextStyle(height: 1.45),
          ),
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(
              color: _calculatorSoft,
              borderRadius: BorderRadius.circular(999),
            ),
            child: const Text(
              'Formula',
              style: TextStyle(
                color: _calculatorBrand,
                fontWeight: FontWeight.w800,
                fontSize: 15,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
            decoration: BoxDecoration(
              color: _calculatorSoft,
              border: Border.all(color: _calculatorLine),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                Text(
                  'Amount ($unit)',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'Pond area (m²) × Water level (m) × Dosage',
                    style: TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                const Divider(height: 8, thickness: 1, color: _calculatorInk),
                const Text('1,000'),
              ],
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Pond area and water level are entered in acres and feet. The '
            'calculator converts them to square metres and metres before '
            'applying the formula.',
            style: TextStyle(
              color: _calculatorMuted,
              fontSize: 13,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            'Descriptions',
            style: TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
          ),
          const SizedBox(height: 8),
          const _ProductFieldDescription(
            label: 'Product type',
            description: 'The product’s physical state: liquid or solid.',
          ),
          const _ProductFieldDescription(
            label: 'Pond area (acres)',
            description: 'The total surface area of the pond.',
          ),
          const _ProductFieldDescription(
            label: 'Water level (ft)',
            description: 'The average water depth of the pond.',
          ),
          const _ProductFieldDescription(
            label: 'Dosage (ppm or mg/L)',
            description: 'The dosage recommended for the product.',
            bottomPadding: 0,
          ),
        ],
      ),
    );
  }
}

class _ProductFieldDescription extends StatelessWidget {
  const _ProductFieldDescription({
    required this.label,
    required this.description,
    this.bottomPadding = 7,
  });

  final String label;
  final String description;
  final double bottomPadding;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: bottomPadding),
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: '$label: ',
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          TextSpan(text: description),
        ],
      ),
      style: const TextStyle(fontSize: 13, height: 1.35),
    ),
  );
}

class _DisinfectantCalculatorSheet extends StatefulWidget {
  const _DisinfectantCalculatorSheet({required this.scrollController});

  final ScrollController scrollController;

  @override
  State<_DisinfectantCalculatorSheet> createState() =>
      _DisinfectantCalculatorSheetState();
}

class _DisinfectantCalculatorSheetState
    extends State<_DisinfectantCalculatorSheet>
    with SessionDraftMixin<_DisinfectantCalculatorSheet> {
  @override
  String get sessionDraftKey => 'calculator/disinfectant';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => fields;

  final fields = {
    'area': TextEditingController(),
    'depth': TextEditingController(),
    'chlorine': TextEditingController(),
    'target': TextEditingController(),
    'bag': TextEditingController(text: '25'),
  };
  DisinfectantProductCalculation? result;
  String? error;

  @override
  void dispose() {
    for (final controller in fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  double read(String key, String label) {
    final value = double.tryParse(fields[key]!.text.trim());
    if (value == null || !value.isFinite || value <= 0 || value > 1e12) {
      throw FormatException('Enter a valid positive number for $label.');
    }
    return value;
  }

  String number(double value, {int decimals = 2}) =>
      NumberFormat.decimalPatternDigits(
        locale: 'en_IN',
        decimalDigits: decimals,
      ).format(value);

  void calculate() {
    FocusScope.of(context).unfocus();
    setState(() {
      result = null;
      error = null;
      try {
        result = ChartCalculations.disinfectantProductAmount(
          areaAcres: read('area', 'pond area'),
          depthFeet: read('depth', 'water level'),
          chlorinePercentage: read('chlorine', 'chlorine percentage'),
          targetPpm: read('target', 'target dosage'),
          bagSizeKg: read('bag', 'bag size'),
        );
      } on FormatException catch (exception) {
        error = exception.message;
      }
    });
  }

  Widget field(String key, String label, String unit, String example) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 7),
            TextField(
              style: FormControlDesign.value,
              key: ValueKey('calculator-disinfectant-$key'),
              controller: fields[key],
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              onChanged: (_) => setState(() {
                result = null;
                error = null;
              }),
              decoration: InputDecoration(
                hintText: 'ex: $example',
                suffixText: unit,
              ),
            ),
          ],
        ),
      );

  Widget resultRow(String label, String value, {bool emphasized = false}) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Text(label)),
            const SizedBox(width: 12),
            Text(
              value,
              style: TextStyle(
                color: _calculatorInk,
                fontWeight: emphasized ? FontWeight.w800 : FontWeight.w700,
                fontSize: emphasized ? 18 : 14,
              ),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => Material(
    key: const ValueKey('calculator-disinfectant-sheet'),
    color: AquaColors.surface,
    clipBehavior: Clip.antiAlias,
    borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
    child: Column(
      children: [
        const SizedBox(height: 10),
        Container(
          width: 42,
          height: 4,
          decoration: BoxDecoration(
            color: _calculatorInputLine,
            borderRadius: BorderRadius.circular(999),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: SingleChildScrollView(
            controller: widget.scrollController,
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Disinfectant dosage calculator',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                const Text(
                  'For bleaching powder or another product that is not 100% '
                  'pure. Enter the active chlorine percentage shown on its label.',
                  style: TextStyle(height: 1.4),
                ),
                const SizedBox(height: 18),
                field('area', 'Pond area (acres)', 'acres', '1'),
                field('depth', 'Water level (ft)', 'ft', '5'),
                field('chlorine', 'Chlorine percentage (%)', '%', '30'),
                field('target', 'Target dosage (ppm)', 'ppm', '25'),
                field('bag', 'Bag size (kg)', 'kg', '25'),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                FilledButton.icon(
                  key: const ValueKey('calculator-disinfectant-calculate'),
                  onPressed: calculate,
                  icon: const Icon(Icons.calculate_outlined),
                  label: const Text('Calculate disinfectant amount'),
                ),
                if (result != null) ...[
                  const SizedBox(height: 18),
                  Container(
                    key: const ValueKey('calculator-disinfectant-result'),
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: _calculatorSoft,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Calculation results',
                          style: TextStyle(
                            color: _calculatorInk,
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 14),
                        resultRow(
                          'Water volume',
                          '${number(result!.waterLitres)} L',
                        ),
                        resultRow(
                          'Active chlorine required',
                          '${number(result!.activeChlorineKg)} kg',
                        ),
                        resultRow(
                          'Product required',
                          '${number(result!.productKg)} kg',
                        ),
                        resultRow(
                          'Exact bags required',
                          number(result!.bagsRequired),
                        ),
                        resultRow(
                          'Full bags to purchase',
                          '${result!.fullBagsToPurchase} bags',
                          emphasized: true,
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class ChartCalculatorDetailScreen extends StatefulWidget {
  const ChartCalculatorDetailScreen({
    super.key,
    required this.species,
    required this.tool,
  });
  final Species species;
  final CalculatorTool tool;
  @override
  State<ChartCalculatorDetailScreen> createState() =>
      _ChartCalculatorDetailScreenState();
}

class _ChartCalculatorDetailScreenState
    extends State<ChartCalculatorDetailScreen>
    with SingleTickerProviderStateMixin {
  late final TabController tabController;
  late CalculatorTool selectedTool;

  @override
  void initState() {
    super.initState();
    selectedTool = widget.tool;
    tabController = TabController(
      length: CalculatorTool.values.length,
      initialIndex: widget.tool.index,
      vsync: this,
    )..addListener(handleTabChange);
  }

  void handleTabChange() {
    final nextTool = CalculatorTool.values[tabController.index];
    if (nextTool != selectedTool && mounted) {
      setState(() => selectedTool = nextTool);
    }
  }

  @override
  void didUpdateWidget(covariant ChartCalculatorDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.tool != oldWidget.tool &&
        tabController.index != widget.tool.index) {
      selectedTool = widget.tool;
      tabController.animateTo(widget.tool.index);
    }
  }

  @override
  void dispose() {
    tabController
      ..removeListener(handleTabChange)
      ..dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _CalculatorPage(
    child: Column(
      children: [
        Material(
          color: AquaColors.surface,
          child: TabBar(
            key: const ValueKey('calculator-tab-bar'),
            controller: tabController,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            dividerColor: _calculatorLine,
            dividerHeight: 1,
            indicatorColor: _calculatorBrand,
            indicatorSize: TabBarIndicatorSize.tab,
            indicatorWeight: 3,
            labelColor: _calculatorBrand,
            unselectedLabelColor: _calculatorMuted,
            labelStyle: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
            ),
            unselectedLabelStyle: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
            tabs: [
              for (final tool in CalculatorTool.values)
                Semantics(
                  key: ValueKey('calculator-tab-${tool.name}'),
                  button: true,
                  selected: selectedTool == tool,
                  child: Tab(text: _tabTitles[tool.index], height: 48),
                ),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            key: const ValueKey('calculator-tab-pages'),
            controller: tabController,
            children: [
              for (final tool in CalculatorTool.values)
                _CalculatorToolPage(
                  key: ValueKey('calculator-page-${tool.name}'),
                  species: widget.species,
                  tool: tool,
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _CalculatorToolPage extends StatefulWidget {
  const _CalculatorToolPage({
    super.key,
    required this.species,
    required this.tool,
  });

  final Species species;
  final CalculatorTool tool;

  @override
  State<_CalculatorToolPage> createState() => _CalculatorToolPageState();
}

class _CalculatorToolPageState extends State<_CalculatorToolPage>
    with AutomaticKeepAliveClientMixin, SessionDraftMixin<_CalculatorToolPage> {
  @override
  String get sessionDraftKey => 'calculator/${widget.species}/${widget.tool}';
  @override
  Map<String, TextEditingController> get sessionDraftControllers => fields;
  @override
  List<SessionDraftValue> get sessionDraftBindings => [
    SessionDraftValue<bool>(
      'survivingDensity',
      () => survivingDensity,
      (value) => survivingDensity = value,
    ),
    SessionDraftValue<bool>(
      'depthFeet',
      () => depthFeet,
      (value) => depthFeet = value,
    ),
    SessionDraftValue<ProductType>(
      'productType',
      () => productType,
      (value) => productType = value,
    ),
  ];

  @override
  bool get wantKeepAlive => true;
  Species get species => widget.species;
  CalculatorTool get tool => widget.tool;
  bool survivingDensity = false, depthFeet = false;
  ProductType productType = ProductType.liquid;
  final fields = {
    for (final name in [
      'count',
      'population',
      'feed',
      'stocked',
      'area',
      'depth',
      'dosage',
      'doc',
    ])
      name: TextEditingController(),
  };
  String? result, detail, error, warning;
  FeedingRate? rate;
  @override
  void dispose() {
    for (final controller in fields.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void clearResult() {
    result = detail = error = warning = null;
    rate = null;
  }

  String number(double value, {int decimals = 2}) =>
      NumberFormat.decimalPatternDigits(
        locale: 'en_IN',
        decimalDigits: decimals,
      ).format(value);
  String countNumber(double value) =>
      number(value, decimals: value == value.roundToDouble() ? 0 : 2);

  double read(String key, String label) {
    final value = double.tryParse(fields[key]!.text.trim());
    if (value == null || !value.isFinite || value <= 0 || value > 1e12) {
      throw FormatException('Enter a valid positive number for $label.');
    }
    return value;
  }

  void calculate() {
    FocusScope.of(context).unfocus();
    setState(() {
      clearResult();
      try {
        final s = species;
        if (tool == CalculatorTool.blindFeed) {
          final totalShrimp = num.tryParse(fields['population']!.text.trim());
          final doc = num.tryParse(fields['doc']!.text.trim());
          if (totalShrimp == null) {
            throw const FormatException('Total shrimp must be a valid number.');
          }
          if (doc == null) {
            throw const FormatException('DOC must be a valid number.');
          }
          final blindFeed = BlindFeedCalculator.calculate(
            totalShrimp: totalShrimp,
            doc: doc,
          );
          result =
              '${number(blindFeed.totalFeedKg, decimals: 3)} kg/day\n'
              'for ${number(blindFeed.totalShrimp.toDouble(), decimals: 0)} shrimp · DOC ${blindFeed.doc}';
          detail =
              '${number(blindFeed.baseFeedGrams.toDouble(), decimals: 0)} g for 25,000 shrimp × '
              '${number(blindFeed.totalShrimp.toDouble(), decimals: 0)} ÷ 25,000 = '
              '${number(blindFeed.totalFeedGrams.toDouble(), decimals: 0)} g/day.\n'
              '${blindFeed.isStockingDay ? 'Stocking day' : 'Week ${blindFeed.week}'} · Total feed for the whole pond for one day.';
          if (blindFeed.extrapolated) {
            warning =
                'This shrimp quantity is outside 25,000–5,00,000. Feed is scaled using the same daily schedule.';
          }
          return;
        }
        if (tool == CalculatorTool.productAmount) {
          final acres = read('area', 'pond area');
          final depth = read('depth', 'water level');
          final dosage = read('dosage', 'dosage');
          final volume = ChartCalculations.pondWaterVolumeLiters(acres, depth);
          final amount = ChartCalculations.productAmount(acres, depth, dosage);
          final unit = productType == ProductType.liquid ? 'L' : 'kg';
          final areaSquareMeters =
              acres * ChartCalculations.squareMetersPerAcre;
          final depthMeters = depth * ChartCalculations.metersPerFoot;
          result = 'Product usage amount\n${number(amount)} $unit';
          detail =
              'Pond area: ${number(areaSquareMeters)} m² (${number(acres)} acres).\n'
              'Water level: ${number(depthMeters)} m (${number(depth)} ft).\n'
              'Water volume: ${number(volume)} L.\n'
              '${number(areaSquareMeters)} × ${number(depthMeters)} × ${number(dosage)} ÷ 1,000 = ${number(amount)} $unit.';
          return;
        }
        if (tool == CalculatorTool.density) {
          final acres = read('area', 'pond area');
          final population = read(
            'population',
            survivingDensity ? 'surviving shrimp' : 'total PL stocked',
          );
          final depth = s == Species.vannamei
              ? read('depth', 'average water depth') * (depthFeet ? .3048 : 1)
              : null;
          final density = ChartCalculations.density(
            s,
            acres,
            population,
            depthMeters: depth,
          );
          final unit = s == Species.vannamei ? 'm³' : 'm²';
          result =
              '${survivingDensity ? 'Estimated current' : 'Stocking'} density is ${number(density)} shrimp/$unit.';
          detail =
              'Pond area: ${number(acres * ChartCalculations.squareMetersPerAcre)} m².'
              '${depth == null ? '' : '\nWater volume: ${number(acres * ChartCalculations.squareMetersPerAcre * depth)} m³.'}'
              '\n${number(population, decimals: 0)} ${survivingDensity ? 'surviving shrimp' : 'PL stocked'} ÷ ${depth == null ? 'area' : 'water volume'}.';
          return;
        }
        final count = read('count', 'count');
        final selectedRate = FeedingChart.forCount(s, count);
        String summary;
        if (tool == CalculatorTool.feed) {
          final population = read('population', 'estimated survival');
          final feed = ChartCalculations.dailyFeed(s, count, population);
          summary =
              '${number(feed)} kg of feed is required daily for '
              '${number(population, decimals: 0)} shrimp at '
              '${countNumber(count)} count.';
          detail =
              '${number(population, decimals: 0)} surviving shrimp · ${number(population * selectedRate.abw / 1000)} kg biomass.';
        } else {
          final feed = read('feed', 'daily feed');
          final biomass = ChartCalculations.biomass(s, count, feed);
          final survivors = ChartCalculations.survivors(s, count, feed);
          if (tool == CalculatorTool.survival) {
            summary =
                'Approximately ${number(survivors, decimals: 0)} shrimp are '
                'surviving at ${countNumber(count)} count with '
                '${number(feed)} kg of daily feed.';
            detail = 'Estimated biomass: ${number(biomass)} kg.';
            if (fields['stocked']!.text.trim().isNotEmpty) {
              final percent = ChartCalculations.survivalPercent(
                survivors,
                read('stocked', 'total PL stocked'),
              );
              detail =
                  '$detail\nEstimated survival: ${number(percent)}% of stocked PL.';
              if (percent > 100) {
                warning =
                    'This estimate exceeds the PL stocked. Check feed, count and stocking inputs; feed-based estimates are not a measured headcount.';
              }
            }
          } else {
            summary =
                'Estimated shrimp biomass is ${number(biomass)} kg at '
                '${countNumber(count)} count with ${number(feed)} kg of '
                'daily feed.';
            detail =
                '${number(feed)} kg daily feed ÷ ${number(selectedRate.percent)}% feeding rate.';
          }
        }
        result = summary;
        rate = selectedRate;
      } on FormatException catch (e) {
        clearResult();
        error = e.message;
      }
    });
  }

  void showProductAmountGuide() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    sheetAnimationStyle: const AnimationStyle(
      duration: Duration(milliseconds: 500),
      reverseDuration: Duration(milliseconds: 350),
    ),
    builder: (context) => DraggableScrollableSheet(
      initialChildSize: .4,
      minChildSize: .4,
      maxChildSize: .85,
      expand: false,
      builder: (context, scrollController) => Material(
        key: const ValueKey('calculator-dosage-sheet'),
        color: AquaColors.surface,
        clipBehavior: Clip.antiAlias,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: _calculatorInputLine,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: SingleChildScrollView(
                controller: scrollController,
                child: _ProductAmountGuide(productType: productType),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  void showDisinfectantCalculator() => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    sheetAnimationStyle: const AnimationStyle(
      duration: Duration(milliseconds: 500),
      reverseDuration: Duration(milliseconds: 350),
    ),
    builder: (context) => DraggableScrollableSheet(
      initialChildSize: .4,
      minChildSize: .4,
      maxChildSize: .92,
      expand: false,
      builder: (context, scrollController) =>
          _DisinfectantCalculatorSheet(scrollController: scrollController),
    ),
  );

  Widget productAmountLearnMore() => Material(
    color: AquaColors.warningSoft,
    borderRadius: BorderRadius.circular(14),
    child: InkWell(
      key: const ValueKey('calculator-dosage-learn-more'),
      borderRadius: BorderRadius.circular(14),
      onTap: showProductAmountGuide,
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          children: [
            Icon(Icons.info_outline_rounded, color: AquaColors.warning),
            SizedBox(width: 10),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(text: 'Learn About Dosage Calculation, '),
                    TextSpan(
                      text: 'Click here.',
                      style: TextStyle(
                        color: _calculatorBrand,
                        fontWeight: FontWeight.w800,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ],
                ),
                style: TextStyle(color: _calculatorInk, fontSize: 14),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget disinfectantCalculatorOption() => Material(
    color: _calculatorSoft,
    borderRadius: BorderRadius.circular(14),
    child: InkWell(
      key: const ValueKey('calculator-disinfectant-option'),
      borderRadius: BorderRadius.circular(14),
      onTap: showDisinfectantCalculator,
      child: const Padding(
        padding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.cleaning_services_outlined, color: _calculatorBrand),
            SizedBox(width: 10),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text:
                          'For disinfectants like bleaching powder or other '
                          'products that are not 100% pure, ',
                    ),
                    TextSpan(
                      text: 'use this calculator.',
                      style: TextStyle(
                        color: _calculatorBrand,
                        fontWeight: FontWeight.w800,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ],
                ),
                style: TextStyle(
                  color: _calculatorInk,
                  fontSize: 14,
                  height: 1.4,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget field(
    String key,
    String label,
    String unit,
    String example, {
    String? helper,
    bool wholeNumber = false,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
        ),
        const SizedBox(height: 8),
        TextField(
          style: FormControlDesign.value,
          key: ValueKey('calculator-$key'),
          controller: fields[key],
          keyboardType: TextInputType.numberWithOptions(decimal: !wholeNumber),
          onChanged: (_) => setState(clearResult),
          decoration: InputDecoration(
            hintText: 'ex: $example',
            hintStyle: const TextStyle(
              color: _calculatorMuted,
              fontWeight: FontWeight.w400,
            ),
            suffixText: unit,
            filled: true,
            fillColor: AquaColors.field,
            helperText: helper,
            helperMaxLines: 2,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(
                color: _calculatorInputLine,
                width: 1.2,
              ),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(
                color: _calculatorInputLine,
                width: 1.2,
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(8),
              borderSide: const BorderSide(color: _calculatorBrand, width: 2),
            ),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AquaColors.field, Colors.white],
        ),
      ),
      child: ListView(
        key: ValueKey('calculator-scroll-${tool.name}'),
        padding: const EdgeInsets.all(20),
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 20),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _calculatorBrand.withValues(alpha: .10),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(_icons[tool.index], color: _calculatorBrand),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _descriptions[tool.index],
                        style: const TextStyle(
                          fontSize: 19,
                          height: 1.3,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 5),
                      const Text(
                        'Enter your details below to get an estimate.',
                        style: TextStyle(color: _calculatorMuted, height: 1.4),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AquaColors.surface,
              border: Border.all(color: _calculatorLine, width: 1.25),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (tool == CalculatorTool.blindFeed) ...[
                  field(
                    'population',
                    'Total Shrimp / PL',
                    'shrimp',
                    '100000',
                    helper: 'Total shrimp or PL stocked.',
                    wholeNumber: true,
                  ),
                  field(
                    'doc',
                    'Day of Culture (DOC)',
                    'day',
                    '0',
                    helper: 'DOC 0 is the stocking day. Enter DOC 0–35.',
                    wholeNumber: true,
                  ),
                  const Padding(
                    padding: EdgeInsets.only(bottom: 16),
                    child: Text(
                      'The result is the total feed for the pond for one day.',
                      style: TextStyle(color: _calculatorMuted, height: 1.4),
                    ),
                  ),
                ],
                if (tool == CalculatorTool.feed ||
                    tool == CalculatorTool.survival ||
                    tool == CalculatorTool.biomass)
                  field('count', 'Shrimp count', 'shrimp/kg', '55'),
                if (tool == CalculatorTool.feed)
                  field(
                    'population',
                    'Estimated survival',
                    'shrimp',
                    '125000',
                    helper: 'Number of surviving shrimp.',
                  ),
                if (tool == CalculatorTool.survival ||
                    tool == CalculatorTool.biomass)
                  field(
                    'feed',
                    'Daily feed',
                    'kg/day',
                    '25',
                    helper: 'Total feed consumed in one day.',
                  ),
                if (tool == CalculatorTool.survival)
                  Material(
                    color: Colors.transparent,
                    child: ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: const Text(
                        'Also calculate survival %',
                        style: TextStyle(fontSize: 14),
                      ),
                      children: [
                        field(
                          'stocked',
                          'Total PL stocked (optional)',
                          'PL',
                          '150000',
                        ),
                      ],
                    ),
                  ),
                if (tool == CalculatorTool.density) ...[
                  field('area', 'Pond area', 'acres', '1.5'),
                  if (species == Species.vannamei) ...[
                    const Text(
                      'Depth unit',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        ChoiceChip(
                          label: const Text('Metres'),
                          selected: !depthFeet,
                          onSelected: (_) => setState(() {
                            depthFeet = false;
                            fields['depth']!.clear();
                            clearResult();
                          }),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: const Text('Feet'),
                          selected: depthFeet,
                          onSelected: (_) => setState(() {
                            depthFeet = true;
                            fields['depth']!.clear();
                            clearResult();
                          }),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    field(
                      'depth',
                      'Average water depth',
                      depthFeet ? 'ft' : 'm',
                      depthFeet ? '5' : '1.5',
                    ),
                  ],
                  AquaDropdownFormField<bool>(
                    initialValue: survivingDensity,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Population to use',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: false,
                        child: Text(
                          'Total PL stocked',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      DropdownMenuItem(
                        value: true,
                        child: Text(
                          'Estimated survival',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                    onChanged: (value) => setState(() {
                      survivingDensity = value!;
                      fields['population']!.clear();
                      clearResult();
                    }),
                  ),
                  const SizedBox(height: 20),
                  field(
                    'population',
                    survivingDensity
                        ? 'Estimated survival'
                        : 'Total PL stocked',
                    'shrimp',
                    '125000',
                  ),
                ],
                if (tool == CalculatorTool.productAmount) ...[
                  AquaDropdownFormField<ProductType>(
                    key: const ValueKey('calculator-product-type'),
                    initialValue: productType,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Product type',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: ProductType.liquid,
                        child: Text('Liquid'),
                      ),
                      DropdownMenuItem(
                        value: ProductType.solid,
                        child: Text('Solid'),
                      ),
                    ],
                    onChanged: (value) => setState(() {
                      productType = value!;
                      clearResult();
                    }),
                  ),
                  const SizedBox(height: 20),
                  field('area', 'Pond area', 'acres', '1'),
                  field('depth', 'Water level', 'ft', '5'),
                  field('dosage', 'Dosage', 'ppm', '25'),
                ],
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: _calculatorBrand,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 17),
                  ),
                  onPressed: calculate,
                  icon: const Icon(Icons.calculate_outlined),
                  label: const Text('Calculate'),
                ),
              ],
            ),
          ),
          if (result != null) ...[
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: AquaColors.brandStrong,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.check_circle_outline,
                        color: AquaColors.successSoft,
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Your result',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      result!,
                      style: const TextStyle(
                        fontSize: 22,
                        height: 1.35,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (tool != CalculatorTool.productAmount)
              Material(
                color: Colors.transparent,
                child: ExpansionTile(
                  title: const Text('How this was calculated'),
                  childrenPadding: const EdgeInsets.all(16),
                  expandedCrossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(detail!),
                    if (rate != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Body weight: ${number(rate!.abw)} g · Feed: ${number(rate!.percent)}% of biomass/day.',
                      ),
                      if (rate!.interpolated)
                        const Text(
                          'Feeding rate interpolated between chart rows.',
                        ),
                    ],
                  ],
                ),
              ),
            if (warning != null)
              Padding(padding: const EdgeInsets.all(12), child: Text(warning!)),
          ],
          if (tool == CalculatorTool.productAmount) ...[
            const SizedBox(height: 14),
            productAmountLearnMore(),
            const SizedBox(height: 10),
            disinfectantCalculatorOption(),
          ],
          if (tool == CalculatorTool.feed ||
              tool == CalculatorTool.survival ||
              tool == CalculatorTool.biomass)
            TextButton.icon(
              onPressed: showChart,
              icon: const Icon(Icons.table_chart_outlined),
              label: const Text('View feeding chart'),
            ),
        ],
      ),
    );
  }

  void showChart() => showDialog<void>(
    context: context,
    builder: (context) => Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: _calculatorBrand,
          foregroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          title: const Text('Feeding chart'),
          leading: IconButton(
            tooltip: 'Close chart',
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.pop(context),
          ),
        ),
        body: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.all(20),
                child: Text('Per 1 lakh shrimp'),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: [
                    for (final label in [
                      'ABW (g)',
                      'Count/kg',
                      'Feed %',
                      'kg/day/lakh',
                      'Tray g/kg',
                      species == Species.tiger ? 'Code' : 'Code (V)',
                      if (species == Species.vannamei) 'Code (T)',
                    ])
                      DataColumn(label: Text(label)),
                  ],
                  rows: [
                    for (final row in FeedingChart.rows(species))
                      DataRow(
                        cells: [
                          for (final value in [
                            row.abw.toInt().toString(),
                            row.count.toStringAsFixed(1),
                            '${row.percent}',
                            row.feedPerLakh.toStringAsFixed(1),
                            '${row.trayGramsPerKg}',
                            row.code,
                            if (species == Species.vannamei) row.alternateCode!,
                          ])
                            DataCell(Text(value)),
                        ],
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
