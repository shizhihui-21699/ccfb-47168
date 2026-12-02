# frozen_string_literal: true

require "minitest/autorun"
require_relative "../lib/lithology"
require_relative "../lib/borehole_log"
require_relative "../lib/model_client"
require_relative "../lib/assistant"

C = Lithology::Component

class TestRockName < Minitest::Test
  def name_of(*pairs)
    comps = pairs.map { |n, p| C.new(n, p) }
    Lithology.rock_name(comps)[:name]
  end

  def test_over_half_is_main_name
    # 其余成分均不足 1%，不入名，只保留主名
    assert_equal "石英", name_of(["石英", 99.5], ["长石", 0.5])
  end

  def test_quarter_to_half_gets_zhi
    assert_equal "长石质石英", name_of(["石英", 60], ["长石", 40])
    # 边界：恰好 25% 也冠以"质"
    assert_equal "长石质石英", name_of(["石英", 60], ["长石", 25])
  end

  def test_exactly_50_is_zhi_not_main
    comps = [C.new("石英", 50), C.new("长石", 50)]
    result = Lithology.rock_name(comps)
    # 两者都未超过一半，取最高者作主名并给出复核提示
    assert_equal "长石质石英", result[:name]
    refute_empty result[:warnings]
  end

  def test_one_to_quarter_gets_han
    assert_equal "含云母石英", name_of(["石英", 80], ["云母", 20])
  end

  def test_below_one_percent_excluded
    assert_equal "石英", name_of(["石英", 99.5], ["云母", 0.5])
  end

  def test_full_order_han_zhi_main
    assert_equal "含云母长石质石英", name_of(["石英", 60], ["长石", 30], ["云母", 10])
  end

  def test_empty_components
    result = Lithology.rock_name([])
    assert_equal "未命名", result[:name]
    refute_empty result[:warnings]
  end
end

class TestColorName < Minitest::Test
  def test_primary_color_goes_last
    colors = [{ "name" => "灰", "primary" => false }, { "name" => "绿", "primary" => true }]
    assert_equal "灰绿色", Lithology.color_name(colors)
  end

  def test_multiple_secondary_colors_keep_order
    colors = [
      { "name" => "黄", "primary" => false },
      { "name" => "灰", "primary" => false },
      { "name" => "绿", "primary" => true }
    ]
    assert_equal "黄灰绿色", Lithology.color_name(colors)
  end
end

class TestSumWarning < Minitest::Test
  def test_exact_100_no_warning
    assert_nil Lithology.sum_warning([C.new("石英", 60), C.new("长石", 40)])
  end

  def test_under_100_flagged
    msg = Lithology.sum_warning([C.new("石英", 60), C.new("长石", 30)])
    assert_includes msg, "90%"
    assert_includes msg, "不足"
  end

  def test_over_100_flagged
    msg = Lithology.sum_warning([C.new("石英", 60), C.new("长石", 50)])
    assert_includes msg, "110%"
    assert_includes msg, "超出"
  end
end

class TestBoreholeCoherence < Minitest::Test
  def layer(*pairs)
    comps = pairs.map { |n, p| C.new(n, p) }
    Lithology::Layer.new(colors: [], structure: "s", texture: "t", components: comps)
  end

  def test_adjacent_layer_reuses_name_when_composition_close
    log = BoreholeLog.new("ZK1")
    l1 = layer(["石英", 60], ["长石", 30], ["云母", 10])
    r1 = log.add_layer(depth: 10.0, layer: l1, proposed_name: "含云母长石质石英")
    assert_equal "含云母长石质石英", r1[:name]

    # 下一层仅"含"级成分含量变化，主名与"质"级相同 → 沿用上层名称
    l2 = layer(["石英", 62], ["长石", 28], ["云母", 8])
    r2 = log.add_layer(depth: 11.0, layer: l2, proposed_name: "含云母长石质石英")
    assert_equal "含云母长石质石英", r2[:name]
    refute_empty r2[:notes]
  end

  def test_different_main_component_not_coherent
    log = BoreholeLog.new("ZK1")
    log.add_layer(depth: 10.0, layer: layer(["石英", 60], ["长石", 40]), proposed_name: "长石质石英")
    r = log.add_layer(depth: 11.0, layer: layer(["长石", 60], ["石英", 40]), proposed_name: "石英质长石")
    assert_equal "石英质长石", r[:name]
    assert_empty r[:notes]
  end
end

class TestAssistantOffline < Minitest::Test
  def test_end_to_end_with_fake_model
    assistant = Assistant.new(model_client: FakeModelClient.new)
    out = assistant.describe_layer(
      hole_id: "ZK1", depth: 12.5,
      dictation: "绿色为主带灰色，中粒结构，块状构造，石英60%，长石30%，云母5%"
    )
    assert_includes out, "灰绿色"           # 主色在后
    assert_includes out, "中粒结构"
    assert_includes out, "块状构造"
    assert_includes out, "定名：含云母长石质石英"
    assert_includes out, "含量合计 95%"      # 不足 100% 被标出
  end

  def test_sum_over_100_flagged_end_to_end
    assistant = Assistant.new(model_client: FakeModelClient.new)
    out = assistant.describe_layer(
      hole_id: "ZK2", depth: 3.0,
      dictation: "红色，块状构造，石英70%，长石40%"
    )
    assert_includes out, "110%"
    assert_includes out, "超出"
  end
end
