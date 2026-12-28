/// Shared spacing and grid rules for the content screens.
double contentPaddingFor(double width) => width < 720 ? 20 : 32;

int gridColumnsFor(double contentWidth) {
  if (contentWidth >= 1280) return 6;
  if (contentWidth >= 1040) return 5;
  if (contentWidth >= 840) return 4;
  if (contentWidth >= 620) return 3;
  return 2;
}

const double kGridSpacing = 20;

double gridItemWidthFor(double contentWidth, int columns) {
  return (contentWidth - (columns - 1) * kGridSpacing) / columns;
}
