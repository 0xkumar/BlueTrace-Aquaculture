import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../app/theme.dart';
import '../../core/domain/feeding_chart.dart';
import '../../core/models/models.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/role_nav.dart';

enum CalculatorTool { feed, survival, biomass, density }

const _titles = [
  'Daily feed',
  'Estimated survival',
  'Estimated biomass',
  'Stocking density',
];
const _descriptions = [
  'Plan your daily feed',
  'Estimate shrimp remaining',
  'Know your pond biomass',
  'Check shrimp per m² or m³',
];
const _icons = [
  Icons.restaurant_rounded,
  Icons.bubble_chart_rounded,
  Icons.monitor_weight_rounded,
  Icons.grid_view_rounded,
];

String _speciesName(Species species) =>
    species == Species.vannamei ? 'Vannamei shrimp' : 'Monodon (Tiger shrimp)';

class FarmerCalculatorScreen extends StatefulWidget {
  const FarmerCalculatorScreen({
    super.key,
    this.initialSpecies = Species.vannamei,
  });
  final Species initialSpecies;
  @override
  State<FarmerCalculatorScreen> createState() => _FarmerCalculatorScreenState();
}

class _FarmerCalculatorScreenState extends State<FarmerCalculatorScreen> {
  late Species species = widget.initialSpecies;
  @override
  Widget build(BuildContext context) => AquaPage(
    title: 'Calculator',
    eyebrow: 'A little clarity for your pond',
    bottomNavigationBar: const RoleNav(role: 'farmer', index: 2),
    child: DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AquaColors.background, AquaColors.background],
        ),
      ),
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            padding: const EdgeInsets.all(5),
            decoration: BoxDecoration(
              color: AquaColors.surface,
              border: Border.all(color: AquaColors.line, width: 1.2),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              children: [
                for (final s in Species.values)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: Semantics(
                        selected: species == s,
                        button: true,
                        child: Material(
                          color: species == s
                              ? AquaColors.brandSoft
                              : Colors.white,
                          borderRadius: BorderRadius.circular(13),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(13),
                            onTap: () => setState(() => species = s),
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 14,
                                horizontal: 6,
                              ),
                              child: Text(
                                s == Species.vannamei
                                    ? 'Vannamei\nShrimp'
                                    : 'Monodon\n(Tiger shrimp)',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: species == s
                                      ? AquaColors.brandStrong
                                      : AquaColors.muted,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          Text(
            'What would you like to know?',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 6),
          const Text('Choose a calculator to get started.'),
          const SizedBox(height: 20),
          for (final tool in CalculatorTool.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: _ToolBanner(
                tool: tool,
                subtitle: _descriptions[tool.index],
                onTap: () => context.push(
                  '/farmer/calculator/${tool.name}?species=${species.name}',
                ),
              ),
            ),
        ],
      ),
    ),
  );
}

class _ToolBanner extends StatelessWidget {
  const _ToolBanner({required this.tool, required this.subtitle, this.onTap});
  final CalculatorTool tool;
  final String subtitle;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(22),
      boxShadow: [
        const BoxShadow(
          color: AquaColors.shadow,
          blurRadius: 16,
          offset: Offset(0, 6),
        ),
      ],
    ),
    child: Material(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: const BorderSide(color: AquaColors.line, width: 1.25),
      ),
      clipBehavior: Clip.antiAlias,
      child: Ink(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [AquaColors.brandSoft, AquaColors.mist],
          ),
        ),
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AquaColors.surface,
                    borderRadius: BorderRadius.circular(15),
                  ),
                  child: Icon(
                    _icons[tool.index],
                    color: AquaColors.ink,
                    size: 26,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _titles[tool.index],
                        style: const TextStyle(
                          color: AquaColors.ink,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Text(
                        subtitle,
                        style: const TextStyle(
                          color: AquaColors.ink,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                if (onTap != null)
                  const Padding(
                    padding: EdgeInsets.only(left: 8),
                    child: Icon(
                      Icons.arrow_forward_rounded,
                      color: AquaColors.ink,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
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
    extends State<ChartCalculatorDetailScreen> {
  Species get species => widget.species;
  CalculatorTool get tool => widget.tool;
  bool survivingDensity = false, depthFeet = false;
  final fields = {
    for (final name in [
      'count',
      'population',
      'feed',
      'stocked',
      'area',
      'depth',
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
              '${number(feed)} kg of feed required daily, based on this chart.';
          detail =
              '${number(population, decimals: 0)} surviving shrimp · ${number(population * selectedRate.abw / 1000)} kg biomass.';
        } else {
          final feed = read('feed', 'daily feed');
          final biomass = ChartCalculations.biomass(s, count, feed);
          final survivors = ChartCalculations.survivors(s, count, feed);
          if (tool == CalculatorTool.survival) {
            summary =
                'Approximately ${number(survivors, decimals: 0)} shrimp are surviving, based on daily feed.';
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
                'Estimated shrimp biomass is ${number(biomass)} kg, based on daily feed.';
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

  Widget field(
    String key,
    String label,
    String unit,
    String example, {
    String? helper,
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
          key: ValueKey('calculator-$key'),
          controller: fields[key],
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(clearResult),
          decoration: InputDecoration(
            hintText: 'ex: $example',
            hintStyle: const TextStyle(
              color: AquaColors.muted,
              fontWeight: FontWeight.w400,
            ),
            suffixText: unit,
            filled: true,
            fillColor: AquaColors.field,
            helperText: helper,
            helperMaxLines: 2,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(
                color: AquaColors.inputLine,
                width: 1.2,
              ),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(
                color: AquaColors.inputLine,
                width: 1.2,
              ),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: AquaColors.brand, width: 2),
            ),
          ),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => AquaPage(
    title: _titles[tool.index],
    eyebrow: _speciesName(species),
    child: DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [AquaColors.field, AquaColors.background],
        ),
      ),
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          _ToolBanner(tool: tool, subtitle: _speciesName(species)),
          const SizedBox(height: 22),
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: AquaColors.surface,
              border: Border.all(color: AquaColors.line, width: 1.25),
              borderRadius: BorderRadius.circular(22),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (tool != CalculatorTool.density)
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
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Depth unit',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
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
                  DropdownButtonFormField<bool>(
                    initialValue: survivingDensity,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Population to use',
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: false,
                        child: Text('Total PL stocked'),
                      ),
                      DropdownMenuItem(
                        value: true,
                        child: Text('Estimated survival'),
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
                    backgroundColor: AquaColors.brand,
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
                gradient: const LinearGradient(
                  colors: [AquaColors.brandSoft, AquaColors.mist],
                ),
                borderRadius: BorderRadius.circular(22),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.check_circle_outline, color: AquaColors.brand),
                      SizedBox(width: 8),
                      Text(
                        'Your result',
                        style: TextStyle(
                          color: AquaColors.ink,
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
                        color: AquaColors.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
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
                    const Text(
                      'Chart-based estimate, not a measured headcount or biomass.',
                    ),
                  ],
                ],
              ),
            ),
            if (warning != null)
              Padding(padding: const EdgeInsets.all(12), child: Text(warning!)),
          ],
          if (tool != CalculatorTool.density)
            TextButton.icon(
              onPressed: showChart,
              icon: const Icon(Icons.table_chart_outlined),
              label: const Text('View feeding chart'),
            ),
        ],
      ),
    ),
  );

  void showChart() => showDialog<void>(
    context: context,
    builder: (context) => Dialog.fullscreen(
      child: Scaffold(
        appBar: AppBar(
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
              Padding(
                padding: const EdgeInsets.all(20),
                child: Text('${_speciesName(species)} · Per 1 lakh shrimp'),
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
