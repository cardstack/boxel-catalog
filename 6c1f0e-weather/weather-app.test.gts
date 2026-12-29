import { module, test } from 'qunit';

import { sampleWeather, WeatherLocation } from './weather-app';

const lisbon = new WeatherLocation({
  name: 'Lisbon',
  country: 'PT',
  latitude: 38.7,
  longitude: -9.1,
});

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
}
