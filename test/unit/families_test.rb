# frozen_string_literal: true

require File.expand_path('../test_helper', __dir__)

# 同じ枠の親子をまとめる規則（設計メモ 4.32）。木は nested set の値だけを持つ値で作る。
class FamiliesTest < ActiveSupport::TestCase
  Node = Struct.new(:id, :root_id, :lft, :rgt)

  # 1 > 2 > 3 と 1 > 4。5 は別の木。
  TREE = [Node.new(1, 1, 1, 8), Node.new(2, 1, 2, 5), Node.new(3, 1, 3, 4), Node.new(4, 1, 6, 7),
          Node.new(5, 5, 1, 2)].freeze

  def families(nodes = TREE)
    RedminePersonalKanban::Families.new(nodes)
  end

  def reorder(lane_ids, visible_ids, moved_ids, families)
    RedminePersonalKanban::Reorder.call(lane_ids: lane_ids, visible_ids: visible_ids, moved_ids: moved_ids,
                                        parents: families.parents(visible_ids))
  end

  def test_ancestor_ids_are_nearest_first
    assert_equal [2, 1], families.ancestor_ids(3)
    assert_equal [1], families.ancestor_ids(4)
    assert_equal [], families.ancestor_ids(5)
  end

  # 木が違えば、lft と rgt が入れ子に見えても親子ではない
  def test_different_trees_are_not_related
    assert_equal [], families([Node.new(1, 1, 1, 8), Node.new(9, 9, 2, 3)]).ancestor_ids(9)
  end

  # 渡していないチケット（見えない親など）は、祖先に出ない
  def test_missing_parent_is_skipped
    assert_equal [1], families(TREE.reject { |node| node.id == 2 }).ancestor_ids(3)
  end

  def test_arrange_puts_descendants_after_their_parent
    assert_equal [5, 1, 4, 2, 3], families.arrange([3, 5, 4, 1, 2])
  end

  def test_arrange_uses_nearest_ancestor_in_lane
    assert_equal [1, 3, 5], families.arrange([1, 5, 3])
    assert_equal({ 3 => 1 }, families.parents([1, 5, 3]))
    assert_equal [3, 5], families.arrange([3, 5])
  end

  def test_depths
    assert_equal({ 1 => 0, 2 => 1, 3 => 2, 5 => 0 }, families.depths([1, 2, 3, 5]))
    assert_equal({ 1 => 0, 3 => 1 }, families.depths([1, 3]))
  end

  def test_no_issues_means_no_families
    none = families([])

    assert_equal [3, 1, 2], none.arrange([3, 1, 2])
    assert_equal({}, none.parents([3, 1, 2]))
    assert_equal({ 3 => 0, 1 => 0 }, none.depths([3, 1]))
  end

  # --- 並べ替えとの組み合わせ ---

  # 保存が P, X, Y, C（C は P の子）で、表示は P, C, X, Y。Z を C と X の間に落とす
  def test_card_dropped_below_a_family_stays_there
    # P = 1、C = 4、X = 11、Y = 12、Z = 13
    order = reorder([1, 11, 12, 4], [1, 4, 13, 11, 12], [13], families)

    assert_equal [1, 13, 11, 12, 4], order
    assert_equal [1, 4, 13, 11, 12], families.arrange(order)
  end

  # 無作為の木と並び（隠れたカード、並べていないカード、別の枠から来たカードを含む）で 1〜3 枚を動かし、保存して
  # 表示し直した順が落とした順と同じになり、動かしたカード以外の相対順が変わらないこと。子孫は一緒に動かさない
  def test_saved_order_shows_what_was_dropped
    random = Random.new(1)
    2000.times do |round|
      nodes = random_nodes(random)
      families = families(nodes)
      moved = nodes.map(&:id).sample(random.rand(1..3), random: random)
      stored, shown = random_lane(nodes, families, random)
      stored, shown = [stored, shown].map { |ids| ids - moved } if random.rand < 0.5 # 別の枠から来た
      wanted = random_drop(shown, moved, families, random)
      order = reorder(stored, wanted, moved, families)
      message = "round #{round}: #{nodes.map(&:to_a)} stored=#{stored} shown=#{shown} moved=#{moved} wanted=#{wanted}"

      assert_equal wanted, families.arrange(order & wanted), message
      assert_equal (stored + (wanted - stored)) - moved, order - moved, message
    end
  end

  private

  # 2〜7 枚のカードの森。親は自分より小さい ID から選ぶ
  def random_nodes(random)
    ids = (1..random.rand(2..7)).to_a
    parents = ids.to_h { |id| [id, id > 1 && random.rand < 0.5 ? random.rand(1...id) : nil] }
    ids.reject { |id| parents[id] }.flat_map { |root| number(root, root, parents, [0]) }
  end

  def number(id, root, parents, counter)
    node = Node.new(id, root, counter[0] += 1)
    children = parents.select { |_, parent| parent == id }.keys
    below = children.flat_map { |child| number(child, root, parents, counter) }
    node.rgt = counter[0] += 1
    [node, *below]
  end

  # [保存した順（101 以降は隠れたカード）, 画面の順（保存した位置のないカードは後ろ）]
  def random_lane(nodes, families, random)
    ids = nodes.map(&:id)
    unplaced = ids.select { random.rand < 0.2 }
    stored = ((ids - unplaced) + (101..(100 + random.rand(0..3))).to_a).shuffle(random: random)
    [stored, families.arrange((stored & ids) + unplaced)]
  end

  # 動かすカードを無作為の位置へ落とす。画面と同じく、落とした後にまとめ直す
  def random_drop(shown, moved, families, random)
    rest = shown - moved
    families.arrange(rest.insert(random.rand(0..rest.size), *moved))
  end
end
