import { FieldDef, field, contains } from '@cardstack/base/card-api';
import StringField from '@cardstack/base/string';
import NumberField from '@cardstack/base/number';
import ColorField from '@cardstack/base/color';
import enumField from '@cardstack/base/enum';

// One named cluster on a board ("Greens", "Venue"). Groups are a list kept on
// the board, not cards of their own.
export class BoardGroup extends FieldDef {
  static displayName = 'Board group';
  @field name = contains(StringField);
  @field description = contains(StringField);
  @field colour = contains(ColorField);
  @field madeBy = contains(enumField(StringField, { options: ['ai', 'me'] }));
  @field order = contains(NumberField);
}
