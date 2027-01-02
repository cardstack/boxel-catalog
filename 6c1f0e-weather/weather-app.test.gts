import { module, test } from 'qunit';
import { click, settled } from '@ember/test-helpers';
import { tracked } from '@glimmer/tracking';

import { renderComponent } from '@cardstack/host/tests/helpers/render-component';
import { setupBaseRealm } from '@cardstack/host/tests/helpers/base-realm';
import { setupRenderingTest } from '@cardstack/host/tests/helpers/setup';

import type { CardContext } from '@cardstack/base/card-api';
import GeoPointField from '@cardstack/catalog/fields/geo-point/geo-point';
import type { KeyReadiness } from '@cardstack/runtime-common';

import {
  sampleWeather,
  WeatherApp,
  WeatherAppView,
  WeatherLocation,
} from './weather-app';

const lisbon = new WeatherLocation({
  name: 'Lisbon',
  country: 'PT',
  geo: new GeoPointField({ lat: 38.7, lon: -9.1 }),
});

const dubai = new WeatherLocation({
  name: 'Dubai',
  country: 'AE',
  geo: new GeoPointField({ lat: 25.3, lon: 55.3 }),
});

// What each key can do, as the host would answer it.
class Keys {
  @tracked shared: KeyReadiness = 'needs-admin';
  @tracked own: KeyReadiness = 'needs-connect';
  // Operations that answer otherwise than the rest of their key's.
  @tracked except: Record<string, KeyReadiness> = {};
  context = {
    canInvoke: () => true,
    keyReadiness: (operation: string) =>
      this.except[operation] ??
      (operation.endsWith('Own') ? this.own : this.shared),
  } as unknown as CardContext;
}

interface Call {
  family: string;
  source: string;
  payload: Record<string, unknown>;
  answer: (celsius: number) => Promise<void>;
  reject: () => Promise<void>;
}

// The app with its calls held until the test answers them, in any order.
function appWith(keys: Keys, locations = [lisbon, dubai]) {
  let calls: Call[] = [];
  const app = new WeatherApp({ units: 'metric', locations });
  let view!: HeldApp;
  class HeldApp extends WeatherAppView {
    constructor(owner: any, args: any) {
      super(owner, args);
      // eslint-disable-next-line @typescript-eslint/no-this-alias
      view = this;
    }
    call<T>(
      family: string,
      source: string,
      payload: Record<string, unknown>,
    ): Promise<T> {
      return new Promise((resolve, reject) => {
        calls.push({
          family,
          source,
          payload,
          answer: async (celsius) => {
            resolve(answerTo(family, payload, celsius) as T);
            await flush();
          },
          reject: async () => {
            reject(new Error('No answer'));
            await flush();
          },
        });
      });
    }
  }
  return {
    app,
    calls,
    get view() {
      return view;
    },
    render: async () => {
      await renderComponent(
        <template>
          <HeldApp @model={{app}} @context={{keys.context}} @canEdit={{true}} />
        </template>,
      );
      await flush();
    },
    // Answers every call for a place in those units.
    answer: async (
      place: WeatherLocation,
      units: string,
      celsius: number,
      from: Call[] = calls,
    ) => {
      for (let call of from.filter(
        ({ payload }) =>
          payload.lat === place.geo.lat && payload.units === units,
      )) {
        await call.answer(celsius);
      }
    },
  };
}

function answerTo(
  family: string,
  { units }: Record<string, unknown>,
  celsius: number,
) {
  if (family === 'airQuality') {
    return { list: [{ main: { aqi: 1 } }] };
  }
  if (family === 'findCity') {
    return [{ name: 'Porto', country: 'PT', lat: 41.1, lon: -8.6 }];
  }
  let temp = units === 'imperial' ? (celsius * 9) / 5 + 32 : celsius;
  let dt = Date.UTC(2026, 3, 15, 9) / 1000;
  let weather = [
    { id: 800, main: 'Clear', description: 'clear sky', icon: '01d' },
  ];
  let main = { temp, temp_min: temp, temp_max: temp };
  return family === 'forecast'
    ? {
        list: [{ dt: dt + 10800, main, weather, pop: 0 }],
        city: { timezone: 0 },
      }
    : {
        dt,
        timezone: 0,
        weather,
        main: { ...main, feels_like: temp, pressure: 1015, humidity: 50 },
        visibility: 10000,
        wind: { speed: 1, deg: 0 },
        clouds: { all: 0 },
        sys: { sunrise: dt - 10800, sunset: dt + 36000 },
      };
}

async function flush() {
  await new Promise((r) => setTimeout(r, 0));
  await settled();
}

// Runs something with the clock stopped.
function atOneInstant(run: () => void) {
  let RealDate = Date;
  let now = RealDate.now();
  globalThis.Date = class extends RealDate {
    constructor() {
      super(now);
    }
  } as DateConstructor;
  try {
    run();
  } finally {
    globalThis.Date = RealDate;
  }
}

function tile(name: string) {
  return `[data-test-weather-place="${name}"] .place-temp`;
}

const SAMPLE = '[data-test-weather-sample]';
const PROBLEM = '[data-test-weather-problem]';

export function runTests() {
  module('Unit | weather app sample data', function () {
    test('a sample place has today, the days after it, and air quality', function (assert) {
      let sample = sampleWeather(lisbon, 'metric')!;
      let { current, days, steps } = sample.weather!;
      assert.strictEqual(steps.length, 40);
      assert.true(days.length >= 5, `${days.length} days`);
      for (let day of days) {
        assert.true(day.min <= day.max);
        assert.true(day.min >= 12 && day.max <= 20, 'stays in its range');
      }
      assert.strictEqual(current.weather[0].icon, '02d', 'morning in Lisbon');
      assert.strictEqual(sample.airQuality!.list[0].main.aqi, 1);
    });

    test('imperial units convert the same sample', function (assert) {
      let celsius = sampleWeather(lisbon, 'metric')!.weather!.current.main.temp;
      let fahrenheit = sampleWeather(lisbon, 'imperial')!.weather!.current.main
        .temp;
      assert.strictEqual(
        Math.round(fahrenheit),
        Math.round((celsius * 9) / 5 + 32),
      );
    });

    test('a place with no sample gets none, even with a sample’s name', function (assert) {
      let elsewhere = new WeatherLocation({ name: 'Lisbon', country: 'US' });
      assert.strictEqual(sampleWeather(elsewhere, 'metric'), undefined);
    });
  });

  module('Rendering | weather app', function (hooks) {
    setupRenderingTest(hooks);
    setupBaseRealm(hooks);

    test('sample weather gives way to live weather once a key is ready', async function (assert) {
      let keys = new Keys();
      let held = appWith(keys);
      await held.render();
      assert.dom(SAMPLE).exists();
      assert.strictEqual(held.calls.length, 0, 'nothing is called for it');

      keys.own = 'ready';
      await flush();
      assert.dom(SAMPLE).doesNotExist();
      await held.answer(lisbon, 'metric', 11);
      assert.dom(tile('Lisbon')).hasText('11°');
      assert.dom(tile('Dubai')).hasText('—', 'not answered yet');
    });

    test('sample weather never hides a key that failed', async function (assert) {
      let keys = new Keys();
      let held = appWith(keys);
      await held.render();

      keys.own = 'over-budget';
      await flush();
      assert.dom(SAMPLE).doesNotExist();
      assert
        .dom('[data-test-weather-state="rate-limited"]')
        .includesText('Today’s limit for your key is used up');

      keys.shared = 'credential-rejected';
      keys.own = 'needs-connect';
      await flush();
      assert.dom(SAMPLE).doesNotExist();
      assert
        .dom('[data-test-weather-state="needs-key"]')
        .includesText('OpenWeatherMap rejected the workspace’s key');

      keys.shared = 'over-budget';
      await flush();
      assert.dom(SAMPLE).doesNotExist();
      assert
        .dom('[data-test-weather-state="needs-key"]')
        .includesText('Today’s weather limit for this workspace is used up');
    });

    test('sample weather never hides one call’s failed key behind another’s need', async function (assert) {
      let keys = new Keys();
      let held = appWith(keys);
      await held.render();
      assert.dom(SAMPLE).exists();
      keys.except = { currentShared: 'credential-rejected' };
      await flush();
      assert.dom(SAMPLE).doesNotExist();
    });

    test('a key’s failure never stops the other key from loading', async function (assert) {
      let keys = new Keys();
      keys.own = 'ready';
      let held = appWith(keys);
      await held.render();
      let withOwnKey = held.calls.splice(0);
      keys.own = 'needs-connect';
      await flush();
      await withOwnKey[0].reject();
      assert.dom(PROBLEM).doesNotExist('it failed after its key went away');
      keys.shared = 'ready';
      await flush();
      assert.deepEqual(
        held.calls.map((c) => c.source),
        ['shared', 'shared', 'shared', 'shared'],
      );

      await held.calls.splice(0)[0].reject();
      assert.dom(PROBLEM).exists('the key in use failed');
      keys.shared = 'needs-admin';
      keys.own = 'ready';
      await flush();
      assert.dom(PROBLEM).doesNotExist('it is no longer in use');
      assert.deepEqual(
        held.calls.map((c) => c.source),
        ['own', 'own', 'own', 'own'],
      );
    });

    test('a key that works again gets only what is missing', async function (assert) {
      let keys = new Keys();
      keys.own = 'ready';
      let held = appWith(keys);
      await held.render();
      await held.answer(lisbon, 'metric', 11);
      await held.answer(dubai, 'metric', 33);

      held.calls.length = 0;
      keys.own = 'rate-limited';
      await flush();
      keys.own = 'ready';
      await flush();
      assert.strictEqual(held.calls.length, 0, 'nothing was missing');

      keys.own = 'rate-limited';
      await flush();
      held.view.setUnits('imperial');
      await flush();
      assert.strictEqual(held.calls.length, 0, 'no key to ask with');
      keys.own = 'ready';
      await flush();
      assert.strictEqual(held.calls.length, 4);
      await held.answer(lisbon, 'imperial', 10);
      assert.dom(tile('Lisbon')).hasText('50°');
    });

    test('a place opened while the weather loads asks for its air quality once', async function (assert) {
      let keys = new Keys();
      keys.own = 'ready';
      let held = appWith(keys);
      await held.render();
      let airCalls = () => held.calls.filter((c) => c.family === 'airQuality');
      await click('[data-test-weather-place="Lisbon"]');
      await flush();
      assert.strictEqual(airCalls().length, 1);
      await held.answer(lisbon, 'metric', 11);
      await held.answer(dubai, 'metric', 33);
      assert.strictEqual(airCalls().length, 1, 'not again after the weather');

      held.view.refresh();
      await flush();
      assert.strictEqual(airCalls().length, 2, 'a refresh asks for it again');
    });

    test('a city search that is over changes nothing', async function (assert) {
      let keys = new Keys();
      keys.own = 'ready';
      let held = appWith(keys);
      await held.render();
      let search = async () => {
        held.view.startAdding();
        held.view.setQuery('Porto');
        held.view.findCity.perform();
        await flush();
        return held.calls.pop()!;
      };
      let first = await search();
      held.view.stopAdding();
      await first.answer(0);
      assert.deepEqual(held.view.matches, [], 'the form was closed');

      let second = await search();
      held.view.stopAdding();
      await second.reject();
      assert.dom(PROBLEM).doesNotExist('the form was closed');

      let third = await search();
      keys.shared = 'ready';
      await flush();
      await third.reject();
      assert.dom(PROBLEM).doesNotExist('its key is no longer in use');

      let fourth = await search();
      await fourth.answer(0);
      assert.strictEqual(held.view.matches.length, 1);
    });

    test('a late answer never shows for another place', async function (assert) {
      let keys = new Keys();
      keys.own = 'ready';
      let held = appWith(keys);
      await held.render();
      await click('[data-test-weather-remove="Lisbon"]');
      await held.answer(lisbon, 'metric', 11);
      assert.dom(tile('Dubai')).hasText('—');
      await held.answer(dubai, 'metric', 33);
      assert.dom(tile('Dubai')).hasText('33°');
    });

    test('a late answer never shows in the wrong units', async function (assert) {
      let keys = new Keys();
      keys.own = 'ready';
      let held = appWith(keys);
      await held.render();
      held.view.setUnits('imperial');
      await flush();
      await held.answer(lisbon, 'imperial', 10);
      await held.answer(lisbon, 'metric', 10);
      assert.dom(tile('Lisbon')).hasText('50°');
    });

    test('a place removed while it loads is asked for again when it’s added back', async function (assert) {
      let keys = new Keys();
      keys.own = 'ready';
      let held = appWith(keys);
      await held.render();
      let first = held.calls.splice(0);
      await click('[data-test-weather-remove="Lisbon"]');
      await held.answer(lisbon, 'metric', 11, first);

      held.view.addCity({
        name: 'Lisbon',
        country: 'PT',
        lat: lisbon.geo.lat,
        lon: lisbon.geo.lon,
      });
      await flush();
      assert.dom(tile('Lisbon')).hasText('—', 'not the old reading');
      assert.deepEqual(
        held.calls.map((c) => c.payload.lat),
        [lisbon.geo.lat, lisbon.geo.lat],
        'Dubai, still on its way, is not asked for again',
      );
      await held.answer(lisbon, 'metric', 12);
      assert.dom(tile('Lisbon')).hasText('12°');
      await held.answer(dubai, 'metric', 33, first);
      assert.dom(tile('Dubai')).hasText('33°');
    });

    test('only a failure that still matters is shown', async function (assert) {
      let keys = new Keys();
      keys.own = 'ready';
      let held = appWith(keys);
      await held.render();
      let [, lisbonForecast, dubaiCurrent] = held.calls.splice(0);
      await click('[data-test-weather-remove="Lisbon"]');
      await lisbonForecast.reject();
      assert.dom(PROBLEM).doesNotExist('its place was removed');

      held.view.setUnits('imperial');
      await flush();
      await dubaiCurrent.reject();
      assert.dom(PROBLEM).doesNotExist('its units are no longer shown');

      let withOwnKey = held.calls.splice(0);
      keys.shared = 'ready';
      await flush();
      await withOwnKey[0].reject();
      assert.dom(PROBLEM).doesNotExist('its key is no longer used');
      await held.answer(dubai, 'imperial', 10);
      assert.dom(tile('Dubai')).hasText('50°');

      await click('[data-test-weather-place="Dubai"]');
      await flush();
      let air = held.calls.find((c) => c.family === 'airQuality')!;
      held.view.setUnits('metric');
      await flush();
      await air.reject();
      assert.dom(PROBLEM).doesNotExist('air quality follows the same rule');

      await held.calls.find((c) => c.payload.units === 'metric')!.reject();
      assert.dom(PROBLEM).exists('a current failure is shown');
    });

    test('a failure is shown even after another load has started', async function (assert) {
      let keys = new Keys();
      keys.own = 'ready';
      let held = appWith(keys);
      await held.render();
      let [, , dubaiCurrent] = held.calls;
      held.view.addCity({ name: 'Porto', country: 'PT', lat: 41.1, lon: -8.6 });
      await flush();
      await dubaiCurrent.reject();
      assert.dom(PROBLEM).exists();
    });

    test('a place without both coordinates asks for them, not for weather', async function (assert) {
      let keys = new Keys();
      let cleared = new WeatherLocation({
        name: 'Lisbon',
        country: 'PT',
        geo: new GeoPointField({ lat: 38.7, lon: null as unknown as number }),
      });
      let nullIsland = new WeatherLocation({
        name: 'Null Island',
        geo: new GeoPointField({ lat: 0, lon: 0 }),
      });
      let held = appWith(keys, [cleared, nullIsland, dubai]);
      await held.render();
      assert.dom(SAMPLE).exists();
      assert.dom(tile('Lisbon')).hasText('—', 'no sample weather either');

      keys.own = 'ready';
      await flush();
      assert.deepEqual(
        held.calls.map((c) => c.payload.lat),
        [0, 0, dubai.geo.lat, dubai.geo.lat],
      );
      await held.answer(nullIsland, 'metric', 28);
      assert.dom(tile('Null Island')).hasText('28°');
      assert
        .dom('[data-test-weather-place="Lisbon"]')
        .includesText('Needs a latitude and a longitude');

      held.calls.length = 0;
      await click('[data-test-weather-place="Lisbon"]');
      await flush();
      assert.dom('[data-test-weather-needs-coordinates]').exists();
      assert.dom('[data-test-weather-radar]').doesNotExist();
      assert.strictEqual(held.calls.length, 0);
    });

    test('an earlier load never replaces a later one, even in the same instant', async function (assert) {
      let keys = new Keys();
      keys.own = 'ready';
      let held = appWith(keys);
      await held.render();
      held.calls.length = 0;
      let first: Call[] = [];
      atOneInstant(() => {
        held.view.refresh();
        first = held.calls.splice(0);
        held.view.refresh();
      });
      assert.strictEqual(first.length, 4);
      assert.strictEqual(held.calls.length, 4);
      await held.answer(lisbon, 'metric', 12);
      await held.answer(lisbon, 'metric', 11, first);
      assert.dom(tile('Lisbon')).hasText('12°');
    });

    test('every call uses the key that is ready now', async function (assert) {
      let keys = new Keys();
      keys.own = 'ready';
      let held = appWith(keys);
      await held.render();
      await held.answer(lisbon, 'metric', 11);
      await held.answer(dubai, 'metric', 33);

      held.calls.length = 0;
      keys.shared = 'ready';
      await flush();
      assert.strictEqual(held.calls.length, 4, 'loads with the shared key');
      held.view.setUnits('imperial');
      await flush();
      await click('[data-test-weather-place="Lisbon"]');
      await flush();
      held.view.setQuery('Porto');
      held.view.findCity.perform();
      await flush();
      let families = new Set(held.calls.map((c) => c.family));
      assert.true(families.has('airQuality') && families.has('findCity'));
      assert.deepEqual(
        [...new Set(held.calls.map((c) => c.source))],
        ['shared'],
      );
    });

    test('only a place without weather is asked for', async function (assert) {
      let keys = new Keys();
      keys.own = 'ready';
      let held = appWith(keys);
      await held.render();
      await held.answer(lisbon, 'metric', 11);
      await held.answer(dubai, 'metric', 33);

      held.calls.length = 0;
      held.view.addCity({ name: 'Porto', country: 'PT', lat: 41.1, lon: -8.6 });
      await flush();
      assert.deepEqual(
        held.calls.map((c) => [c.family, c.payload.lat]),
        [
          ['current', 41.1],
          ['forecast', 41.1],
        ],
      );

      held.calls.length = 0;
      await click('[data-test-weather-remove="Porto"]');
      await flush();
      assert.strictEqual(held.calls.length, 0, 'removing asks for nothing');
      assert.dom(tile('Lisbon')).hasText('11°');

      held.view.refresh();
      await flush();
      assert.strictEqual(held.calls.length, 4, 'a refresh asks for them all');
    });
  });
}
