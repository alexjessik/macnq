/* Public CI stub: declarations only (the real header and engine are not in this tree). */
#ifndef NQCORE_H
#define NQCORE_H

#include <stdint.h>

int  nq_open(const char *mbPath, const char *userDir);

void nq_lstd_disable(int off);
void nq_close(void);

void nq_set_import(const char *path);
int  nq_import_count(void);

int  nq_import_mode(void);
int  nq_max_codes(void);
int  nq_is_key(unsigned ch);
int  nq_ready(void);

#define NQ_OPT_ASSOC            0
#define NQ_OPT_PHRASE           1
#define NQ_OPT_STEPHINT         2
#define NQ_OPT_CODEHINT         3
#define NQ_OPT_SPACEDUP         4
#define NQ_OPT_ENTERRAW         5
#define NQ_OPT_NOEMPTYLOCK      6
#define NQ_OPT_AUTOCOMMITDUP    7
#define NQ_OPT_USERFIRST        8
#define NQ_OPT_ASSOCENTER       9
#define NQ_OPT_SLASHDUN        10
#define NQ_OPT_TRAD            11
#define NQ_OPT_GUESSEMPTY      12
#define NQ_OPT_GUESSDUP        13
#define NQ_OPT_GUESSUNIQ       14
#define NQ_OPT_AUTOFREQ        15
#define NQ_OPT_COUNT           16
void nq_set_opt(int opt, int on);

void nq_freq_set_cap(int cap);
int  nq_freq_count(void);
int  nq_get_opt(int opt);

int nq_char(unsigned ch, int chinesePunct);
int nq_backspace(void);
int nq_enter(void);
int nq_escape(void);
int nq_commit_raw(void);
int nq_select(int index);
int nq_move_up(int index);
int nq_toggle_record(void);
void nq_passed(unsigned ch);

int nq_result(uint16_t *buf, int cap);

int nq_code(uint16_t *buf, int cap);
int nq_is_locked(void);
int nq_is_assoc(void);
int nq_is_recording(void);
int nq_cand_count(void);
int nq_cand_word(int i, uint16_t *buf, int cap);
int nq_cand_hint(int i, uint16_t *buf, int cap);
int nq_cand_is_user(int i);
int nq_cand_can_move(int i);

int nq_cand_is_guess(int i);
int nq_guess_dict_count(void);
int nq_gap_at(void);

int nq_cand_demoted(int i);
int nq_word_demoted(const uint16_t *w, int l);
int nq_lxkh_count(void);

int nq_take_newword(uint16_t *code, int *clen, uint16_t *word, int *wlen);
int nq_user_add(const uint16_t *code, int clen, const uint16_t *word, int wlen);
int nq_user_del_cand(int i);
int nq_make_code(const uint16_t *word, int wlen, uint16_t *out);
int nq_user_count(void);

int nq_py_open(const char *path);
void nq_py_close(void);

int nq_py_search(const char *letters, int len);
int nq_py_cand(int i, uint16_t *buf, int cap);
int nq_py_consumed(int i);
int nq_py_exact(int i);

int nq_py_assoc(const uint16_t *head, int hl);
int nq_py_assoc_word(int i, uint16_t *buf, int cap);

int nq_word_code(const uint16_t *word, int wlen, uint16_t *out, int cap);

unsigned nq_simplified_char(unsigned ch);
int nq_to_output(uint16_t *buf, int len);

int nq_s2t_text(uint16_t *buf, int len);

void nq_record_text(const uint16_t *word, int wlen);

int nq_guess_count(void);
int nq_guess_word(int i, uint16_t *buf, int cap);

int nq_locked4(uint16_t *out );
int nq_exact_count(const uint16_t *code, int len);
int nq_exact_word(int i, uint16_t *buf, int cap);

int nq_t9w_search(const char *digits, int nd, const char *pinned, int np);
int nq_t9w_cand(int i, uint16_t *buf, int cap);
int nq_t9w_cand_code(int i, uint16_t *buf, int cap);
int nq_t9w_cand_flags(int i);
int nq_t9w_code_count(void);
int nq_t9w_code(int i, char *buf, int cap);

int nq_t9p_search(const char *digits, int nd, const char *pinned, int np);
int nq_t9p_cand(int i, uint16_t *buf, int cap);
int nq_t9p_consumed(int i);
int nq_t9p_exact(int i);
int nq_t9p_cand_py(int i, char *buf, int cap);
int nq_t9p_syllables(const char *digits, int nd);
int nq_t9p_syllable(int i, char *buf, int cap);

int nq_has_result(void);

void nq_t9_prepare(void);

double nq_image_load_time(void);

#endif
