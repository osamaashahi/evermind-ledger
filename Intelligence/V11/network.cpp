// V11 fork of the frozen V10 engine. The joint head scores whole transactions
// against no-event and review outcomes. The other heads retain V10 offsets.
#include <algorithm>
#include <array>
#include <cmath>
#include <fstream>
#include <iomanip>
#include <iostream>
#include <numeric>
#include <random>
#include <stdexcept>
#include <vector>

namespace {
using namespace std;
constexpr int D = 40, G = 35, L = 25, MaxItem = 12;
constexpr int C1 = 0, C2 = C1 + (3*D+1)*D, C3 = C2 + (3*D+1)*D, Global = C3 + (3*D+1)*D;
constexpr int Local = Global + (2*D+1)*G, Emb = Local + (D+1)*L;
constexpr int Batch = 32;

struct Word {
    int kind;
    vector<int> ids;
    int role = -1;
};
struct Row {
    int intent, event, ready, reason, start, end, paid, bill, repeat;
    vector<Word> words;
};

void require(bool ok, const char* message) {
    if (!ok) throw runtime_error(message);
}

vector<Row> load(istream& source, int& vocab) {
    int count = 0;
    source >> vocab >> count;
    require(source.good() && count > 0 && count <= 100000 && vocab > 0 && vocab < 1000000,
            "invalid dataset");
    vector<Row> rows(count);
    for (auto& r : rows) {
        int n = 0;
        source >> r.intent >> r.event >> r.ready >> r.reason >> r.start >> r.end
               >> r.paid >> r.bill >> r.repeat >> n;
        require(source.good() && n >= 1 && n <= 4096 && r.repeat >= 1 && r.repeat <= 4,
                "invalid row");
        r.words.resize(n);
        require((r.start == -2 && r.end == -2) || (r.start == -1 && r.end == -1) ||
                (r.start >= 0 && r.start <= r.end && r.end < n), "bad item interval");
        for (auto& t : r.words) {
            int m = 0;
            source >> t.kind >> t.role >> m;
            require(t.role == -1 || (t.kind == 2 && t.role >= 0 && t.role < 8), "bad role");
            require(source.good() && m >= 1 && m <= 128 && 0 <= t.kind && t.kind < 4, "bad token");
            t.ids.resize(m);
            for (auto& id : t.ids) {
                source >> id;
                require(source.good() && 0 <= id && id < vocab, "bad feature");
            }
        }
    }
    return rows;
}

struct State {
    array<float,D> x{}, mid{}, ctx{}, h{}, dh{}, dc{}, dm{}, dx{};
    array<float,L> local{}, grad{};
    vector<int> ids;
    float scale = 0;
};

template<size_t N>
void add(array<float,N>& out, float factor, const float* w) {
    for (size_t j = 0; j < N; ++j) out[j] += factor*w[j];
}

template<size_t N>
float backward(float x, const array<float,N>& dy, const float* w, float* grad) {
    float sum = 0.f;
    for (size_t j = 0; j < N; ++j) {
        grad[j] += x*dy[j];
        sum += dy[j]*w[j];
    }
    return sum;
}

// Score the gold interval jointly. The null alternative is a learned sentence logit.
float cross_entropy(const vector<float>& scores, int target, float scale, vector<float>& grad) {
    require(target >= 0 && target < int(scores.size()), "bad target");
    float best = *max_element(scores.begin(), scores.end()), total = 0;
    grad.resize(scores.size());
    for (size_t i = 0; i < scores.size(); ++i)
        total += grad[i] = exp(scores[i]-best);
    for (float& x : grad) x *= scale / total;
    grad[target] -= scale;
    return (log(total) + best - scores[target])*scale;
}

struct Model {
    vector<float> w, dw, squares;
    vector<int> touched;
    vector<bool> seen;
    mt19937 rng;
    array<float,G> logits{};
    vector<State> states;

    Model(int vocab, unsigned seed) : w(Emb+vocab*D), dw(w.size()), squares(w.size(), .05f),
                                      seen(vocab), rng(seed) {
        for (int i = 0; i < int(w.size()); ++i) {
            float radius = i >= Emb ? .32f : (i < Global ? .195f : .23f);
            w[i] = (2.f*(rng()/4294967296.f)-1.f)*radius;
        }
    }

    void update(float rate) {
        auto step = [&](int lo, int hi) {
            for (int i = lo; i < hi; ++i) {
                float g = dw[i];
                squares[i] += g*g;
                w[i] -= rate * g / sqrt(squares[i]);
                dw[i] = 0;
            }
        };
        step(0, Emb);
        for (int k : touched) {
            step(Emb+k*D, Emb+(k+1)*D);
            seen[k] = false;
        }
        touched.clear();
    }

    float run(const Row& row, bool learn, bool dropout=false) {
        int n = int(row.words.size());
        states.resize(n);
        for (int i = 0; i < n; ++i) {
            auto& s = states[i];
            s.x.fill(0); s.dx.fill(0); s.dm.fill(0); s.dc.fill(0); s.dh.fill(0); s.grad.fill(0);
            s.ids.clear();
            for (int k : row.words[i].ids) {
                if (dropout && !s.ids.empty() && rng()%100 < 16) continue;
                s.ids.push_back(k);
            }
            s.scale = 1.f/sqrt(float(s.ids.size()));
            for (int k : s.ids) add(s.x, s.scale, &w[Emb+k*D]);
        }
        // Each token sees up to seven neighbors per side through dilations 1, 2, 4.
        for (int layer = 0; layer < 3; ++layer) {
            int base = layer == 2 ? C3 : layer ? C2 : C1;
            for (int i = 0; i < n; ++i) {
                auto& s = states[i];
                auto& y = layer == 2 ? s.h : layer ? s.ctx : s.mid;
                copy_n(&w[base+3*D*D], D, y.begin());
                for (int side = -1; side <= 1; ++side) {
                    int t = i+side*(1<<layer);
                    if (t < 0 || t >= n) continue;
                    auto& x = layer == 2 ? states[t].ctx : layer ? states[t].mid : states[t].x;
                    for (int a = 0; a < D; ++a)
                        add(y, x[a], &w[base+((side+1)*D+a)*D]);
                }
                for (int j = 0; j < D; ++j)
                    y[j] = tanh(y[j]+(layer == 2 ? s.ctx[j] : layer ? s.mid[j] : 0.f));
            }
        }
        array<float,2*D> pooled{};
        array<int,D> winner{};
        fill_n(pooled.begin(), D, -2.f);
        for (int i = 0; i < n; ++i) {
            auto& s = states[i];
            copy_n(&w[Local+D*L], L, s.local.begin());
            for (int j = 0; j < D; ++j) {
                add(s.local, s.h[j], &w[Local+j*L]);
                if (s.h[j] > pooled[j]) {
                    pooled[j] = s.h[j];
                    winner[j] = i;
                }
                pooled[j+D] += s.h[j]/n;
            }
        }
        copy_n(&w[Global+2*D*G], G, logits.begin());
        for (int j = 0; j < 2*D; ++j) add(logits, pooled[j], &w[Global+j*G]);
        if (!learn) return 0;
        float loss = 0.f;
        vector<float> grad;
        array<float,G> dg{};
        auto head = [&](int base, int width, int gold, float weight) {
            if (gold < 0) return;
            vector<float> scores(logits.begin()+base, logits.begin()+base+width);
            loss += cross_entropy(scores, gold, weight, grad);
            copy(grad.begin(), grad.end(), dg.begin()+base);
        };
        head(0,10,row.intent,1.f);
        head(10,2,row.event,.70f);
        head(12,2,row.ready,row.event ? .85f : .23f);
        head(14,7,row.reason,.65f);
        // A token's role combines local evidence with sentence-level context.
        // Positions without a role annotation contribute no role gradient.
        for (int i = 0; i < n; ++i) {
            auto& s = states[i];
            int target = row.words[i].role;
            if (target >= 0) {
                vector<float> roles;
                for (int j = 0; j < 8; ++j)
                    roles.push_back(s.local[5+j] + .5f*logits[24+j]);
                loss += cross_entropy(roles, target, .75f, grad);
                for (int j = 0; j < 8; ++j) {
                    s.grad[5+j] += grad[j];
                    dg[24+j] += .5f*grad[j];
                }
            }
            if (row.start >= -1) {
                int inside = row.start >= 0 && i >= row.start && i <= row.end;
                loss += cross_entropy({0.f, s.local[2]}, inside, .45f/n, grad);
                s.grad[2] += grad[1];
            }
        }
        for (int field = 0; field < 3; ++field) {
            int a = field == 0 ? row.start : field == 1 ? row.paid : row.bill;
            int b = field == 0 ? row.end : a;
            if (a < -1) continue; // no annotation
            vector<float> scores{logits[21+field]};
            vector<pair<int,int>> spans{{-1,-1}};
            int gold = a < 0 ? 0 : -1;
            for (int i = 0; i < n; ++i) {
                int first = row.words[i].kind;
                if (field ? first != 2 : (first != 1 && first != 2)) continue;
                bool has_word = false;
                float inside = 0;
                for (int j = i; j < min(n, i+(field ? 1 : MaxItem)); ++j) {
                    int kind = row.words[j].kind;
                    if (!field && kind == 3) break;
                    has_word |= kind == 1;
                    inside += states[j].local[2];
                    if (!field && (!has_word || (kind != 1 && kind != 2))) continue;
                    if (i == a && j == b) gold = int(scores.size());
                    scores.push_back(field ? states[i].local[2+field] :
                                     states[i].local[0]+states[j].local[1]+inside*.5f);
                    spans.emplace_back(i,j);
                }
            }
            if (gold < 0 || scores.size() == 1) continue;
            loss += cross_entropy(scores, gold, field == 0 ? 1.10f : .95f, grad);
            dg[21+field] = grad[0];
            for (int q = 1; q < int(spans.size()); ++q) {
                auto [i,j] = spans[q];
                if (field) states[i].grad[2+field] += grad[q];
                else {
                    states[i].grad[0] += grad[q];
                    states[j].grad[1] += grad[q];
                    for (int k = i; k <= j; ++k) states[k].grad[2] += .5f*grad[q];
                }
            }
        }
        // One conditional distribution over none, review and every disjoint
        // (item start, item end, personal amount) triple. An unannotated
        // positive must never be treated as a negative. A complete proposal
        // requires exactly one number, as in the frozen eligibility policy.
        if (row.ready >= 0) {
            int p = -1, numbers = 0;
            for (int i = 0; i < n; ++i) if (row.words[i].kind == 2) { p = i; ++numbers; }
            if (numbers == 1) {
                vector<float> scores{logits[32], logits[33]};
                vector<pair<int,int>> spans;
                int gold = row.ready ? -1 : row.event;
                const auto& price = states[p].local;
                for (int i = 0; i < n; ++i) {
                    if (row.words[i].kind != 1) continue;
                    float inside = 0;
                    for (int j = i; j < min(n, i+MaxItem); ++j) {
                        int kind = row.words[j].kind;
                        if (kind >= 2) break;
                        inside += states[j].local[2];
                        if (kind != 1) continue;
                        const auto& left = states[i].local;
                        const auto& right = states[j].local;
                        float score = logits[34]+.5f*(left[0]+right[1]+.5f*inside+price[3]);
                        // Low-rank compatibility of both endpoints with the
                        // contextual price, trained through the same softmax.
                        for (int k = 0; k < 4; ++k)
                            score += .25f*(left[13+k]+right[17+k])*price[21+k];
                        if (row.ready && row.start == i && row.end == j && row.paid == p)
                            gold = int(scores.size());
                        scores.push_back(score);
                        spans.emplace_back(i,j);
                    }
                }
                if (gold >= 0) {
                    loss += cross_entropy(scores, gold, row.event ? 1.1f : .55f, grad);
                    dg[32] += grad[0];
                    dg[33] += grad[1];
                    for (size_t q = 0; q < spans.size(); ++q) {
                        auto [i,j] = spans[q];
                        float g = grad[q+2];
                        dg[34] += g;
                        states[i].grad[0] += .5f*g;
                        states[j].grad[1] += .5f*g;
                        states[p].grad[3] += .5f*g;
                        for (int t = i; t <= j; ++t) states[t].grad[2] += .25f*g;
                        for (int k = 0; k < 4; ++k) {
                            states[i].grad[13+k] += .25f*g*price[21+k];
                            states[j].grad[17+k] += .25f*g*price[21+k];
                            states[p].grad[21+k] += .25f*g*(states[i].local[13+k]+states[j].local[17+k]);
                        }
                    }
                }
            }
        }
        for (int j = 0; j < G; ++j) dw[Global+2*D*G+j] += dg[j];
        for (int j = 0; j < D; ++j) {
            int ix = Global+j*G;
            states[winner[j]].dh[j] += backward(pooled[j], dg, &w[ix], &dw[ix]);
            ix += D*G;
            float g = backward(pooled[j+D], dg, &w[ix], &dw[ix])/n;
            for (auto& s : states) s.dh[j] += g;
        }
        for (auto& s : states) {
            for (int j = 0; j < L; ++j) dw[Local+D*L+j] += s.grad[j];
            for (int j = 0; j < D; ++j)
                s.dh[j] += backward(s.h[j], s.grad, &w[Local+j*L], &dw[Local+j*L]);
        }
        for (int layer = 2; layer >= 0; --layer) {
            int base = layer == 2 ? C3 : layer ? C2 : C1;
            for (int i = 0; i < n; ++i) {
                auto& s = states[i];
                auto& y = layer == 2 ? s.h : layer ? s.ctx : s.mid;
                auto& g = layer == 2 ? s.dh : layer ? s.dc : s.dm;
                for (int j = 0; j < D; ++j) {
                    g[j] *= 1-y[j]*y[j];
                    if (layer == 2) s.dc[j] += g[j];
                    else if (layer) s.dm[j] += g[j];
                    dw[base+3*D*D+j] += g[j];
                }
                for (int side = -1; side <= 1; ++side) {
                    int t = i+side*(1<<layer);
                    if (t < 0 || t >= n) continue;
                    auto& x = layer == 2 ? states[t].ctx : layer ? states[t].mid : states[t].x;
                    auto& dx = layer == 2 ? states[t].dc : layer ? states[t].dm : states[t].dx;
                    for (int a = 0; a < D; ++a) {
                        int ix = base+((side+1)*D+a)*D;
                        dx[a] += backward(x[a], g, &w[ix], &dw[ix]);
                    }
                }
            }
        }
        for (auto& s : states) for (int k : s.ids) {
            if (!seen[k]) { seen[k] = true; touched.push_back(k); }
            for (int j = 0; j < D; ++j) dw[Emb+k*D+j] += s.scale*s.dx[j];
        }
        return loss;
    }
};

void check_gradient(bool joint) {
    Row row{0,1,0,4,1,2,3,5,1,{}};
    for (int i = 0; i < 6; ++i)
        row.words.push_back({i == 3 || i == 5 ? 2 : 1, {i,i+1}});
    row.words[3].role = 0;
    row.words[5].role = 1;
    if (joint) {
        row.ready = 1;
        row.reason = 0;
        row.bill = -1;
        row.words[5].kind = 1;
        row.words[5].role = -1;
    }
    Model model(7, 401);
    model.run(row, true);
    auto ref = model.dw;
    for (auto [first, last] : vector<pair<int,int>>{{C1,C2},{C2,C3},{C3,Global},{Global,Local},{Local,Emb},
                                                     {Emb,int(model.w.size())}}) {
        // Check a high-magnitude partial derivative in each parameter block.
        int k = first;
        if (joint && first == Local) {
            k = first+13;
            for (int i = first; i < last; ++i)
                if ((i-first)%L >= 13 && abs(ref[i]) > abs(ref[k])) k = i;
        } else {
            for (int i = first; i < last; ++i) if (abs(ref[i]) > abs(ref[k])) k = i;
        }
        const float eps = .0005f, saved = model.w[k];
        model.w[k] = saved + eps;
        float plus = model.run(row, true);
        model.w[k] = saved - eps;
        float minus = model.run(row, true);
        model.w[k] = saved;
        float numeric = (plus-minus)/(2*eps);
        require(isfinite(numeric) && abs(ref[k]) > .001f &&
                abs(numeric-ref[k]) < .005f + .01f*abs(ref[k]), "gradient mismatch");
    }
    cout << "Gradient checks passed in all six parameter blocks\n";
}
} // namespace

int main(int argc, char** argv) try {
    ios::sync_with_stdio(false);
    cin.tie(nullptr);
    if (argc == 2 && string(argv[1]) == "check") { check_gradient(false); check_gradient(true); return 0; }
    require(argc >= 3, "usage: network train|score weights [seed epochs]");
    int vocab = 0;
    auto rows = load(cin, vocab);
    if (string(argv[1]) == "train") {
        require(argc == 5, "seed and epochs required");
        Model model(vocab, stoul(argv[3]));
        int epochs = stoi(argv[4]);
        for (int epoch = 0; epoch < epochs; ++epoch) {
            vector<int> ids;
            for (int i = 0; i < int(rows.size()); ++i) {
                int times = rows[i].repeat;
                if (times == 1 && (epoch+i)%3 != 0) continue;
                for (int j = 0; j < max(1,times-1); ++j) ids.push_back(i);
            }
            for (size_t i = ids.size(); i > 1; --i) swap(ids[i-1], ids[model.rng()%i]);
            double loss = 0;
            for (size_t i = 0; i < ids.size(); ++i) {
                loss += model.run(rows[ids[i]], true, true);
                if ((i+1)%Batch == 0 || i+1 == ids.size())
                    model.update(.058f*(1.f-.55f*epoch/epochs));
            }
            require(isfinite(loss), "nonfinite loss");
            cerr << "epoch " << epoch+1 << " loss " << loss/ids.size() << '\n';
        }
        ofstream file(argv[2], ios::binary);
        file.write(reinterpret_cast<const char*>(model.w.data()), model.w.size()*sizeof(float));
        file.close();
        require(file.good(), "failed to save model");
    } else {
        require(string(argv[1]) == "score", "unknown operation");
        Model model(vocab, 1);
        ifstream file(argv[2], ios::binary);
        file.read(reinterpret_cast<char*>(model.w.data()), model.w.size()*sizeof(float));
        require(file.good() && file.peek() == EOF, "wrong model size");
        cout << setprecision(9);
        for (const auto& row : rows) {
            model.run(row, false);
            for (float x : model.logits) cout << x << ' ';
            for (auto& s : model.states) for (float x : s.local) cout << x << ' ';
            cout << '\n';
        }
    }
    return 0;
} catch (const exception& e) {
    cerr << e.what() << '\n';
    return 1;
}
